import Darwin
import Foundation

public struct Receipt: Sendable {
    public let moved: Int
    public let movedBytes: Int64
    public let requested: Int
    public let errors: [String]
}

public struct LogEntry: Identifiable, Codable, Sendable {
    public let id: UUID
    public let date: Date
    public let path: String
    public let outcome: String
    public let detail: String
}

public struct Journal: Sendable {
    public let file: URL
    private let redactPaths: Bool

    public init() { self.init(redactPaths: false) }

    public init(redactPaths: Bool) {
        self.init(directory: FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/GomiClean"), redactPaths: redactPaths)
    }

    init(directory: URL, redactPaths: Bool = false) {
        file = directory.appendingPathComponent("Operations.jsonl")
        self.redactPaths = redactPaths
    }

    private func handle(writing: Bool) throws -> FileHandle {
        if writing {
            let folder = file.deletingLastPathComponent()
            if !FileManager.default.fileExists(atPath: folder.path) {
                guard try Stamp(folder.deletingLastPathComponent()).isDirectory,
                      mkdir(folder.path, 0o700) == 0 else {
                    throw ReviewIssue("Cannot create the activity log folder.")
                }
            }
        }
        let flags = (writing ? O_WRONLY | O_APPEND | O_CREAT : O_RDONLY)
            | O_NOFOLLOW_ANY | O_CLOEXEC | O_NONBLOCK
        let fd = open(file.path, flags, 0o600)
        guard fd >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        var stats = stat()
        guard fstat(fd, &stats) == 0, stats.st_mode & S_IFMT == S_IFREG,
              stats.st_uid == getuid(), stats.st_nlink == 1, stats.st_mode & 0o077 == 0 else {
            close(fd)
            throw ReviewIssue("The log must be a private file owned by the current user.")
        }
        return FileHandle(fileDescriptor: fd, closeOnDealloc: true)
    }

    /// One descriptor per batch. A replaced, truncated or newly public log
    /// must stop the batch instead of silently starting a new history.
    fileprivate struct Writer {
        private let file: URL
        private let handle: FileHandle
        private let redactPaths: Bool
        private var expected: Stamp

        init(_ journal: Journal) throws {
            file = journal.file
            redactPaths = journal.redactPaths
            handle = try journal.handle(writing: true)
            expected = try Stamp(descriptor: handle.fileDescriptor)
            try verify()
        }

        func verify() throws {
            guard expected.isRegular, expected.links == 1, expected.owner == getuid(),
                  expected.mode & 0o077 == 0, expected.mode & S_IWUSR != 0,
                  try Stamp(file) == expected else {
                throw ReviewIssue("The activity log changed or is no longer private and writable.")
            }
        }

        /// A fresh, random marker links two entries without hashing a path
        /// or enabling tracking of the same item across different cleanups.
        func label(for url: URL) -> String {
            redactPaths ? "Private item \(UUID().uuidString)" : url.path
        }

        mutating func append(_ label: String, _ outcome: String, kind: Kind, error: String? = nil) throws {
            // Localized errors can include the filename or the full path.
            let detail = redactPaths ? kind.rawValue : (error ?? (outcome == "Confirmed" ? kind.rawValue : ""))
            var data = try JSONEncoder().encode(LogEntry(id: UUID(), date: Date(), path: label,
                                                         outcome: outcome, detail: detail))
            data.append(10)
            try verify()
            let end = expected.size + Int64(data.count)
            try handle.write(contentsOf: data)
            expected = try Stamp(descriptor: handle.fileDescriptor)
            guard expected.size == end else { throw ReviewIssue("Unexpected activity log length.") }
            try verify()
        }
    }

    public func recent() throws -> [LogEntry] {
        let handle: FileHandle
        do { handle = try self.handle(writing: false) }
        catch let error as POSIXError where error.code == .ENOENT { return [] }
        defer { try? handle.close() }
        let end = try handle.seekToEnd()
        try handle.seek(toOffset: end > 524288 ? end - 524288 : 0)
        let data = try handle.read(upToCount: 524288) ?? Data()
        let decoder = JSONDecoder()
        return data.split(separator: 10).reversed().prefix(500).compactMap {
            try? decoder.decode(LogEntry.self, from: Data($0))
        }
    }
}

public struct Trash: Sendable {
    private let journal: Journal
    private let move: @Sendable (URL) throws -> Void

    public init() { self.init(redactPaths: false) }

    public init(redactPaths: Bool) {
        self.init(journal: Journal(redactPaths: redactPaths)) {
            try FileManager.default.trashItem(at: $0, resultingItemURL: nil)
        }
    }

    init(journal: Journal, move: @escaping @Sendable (URL) throws -> Void) {
        self.journal = journal
        self.move = move
    }

    /// The caller must pass the exact selection shown in the confirmation sheet.
    /// No permanent-delete fallback, no elevation, no recursive removal.
    public func execute(_ review: Review, selection: Set<URL>, confirmed: Bool,
                        progress: @Sendable (_ processed: Int, _ movedBytes: Int64) -> Void = { _, _ in }) throws -> Receipt {
        let items = review.items.filter { selection.contains($0.id) }
        guard confirmed, !items.isEmpty, items.count == selection.count,
              Set(items.map(\.id)) == selection,
              Set(items.map { $0.stamp.identity }).count == items.count else {
            throw ReviewIssue("Missing, invalid, or unconfirmed selection.")
        }
        if let app = review.app, items.first?.url != app.url || review.catalog == nil {
            throw ReviewIssue("Select the app to remove its leftovers.")
        }
        try review.submit()
        var writer: Journal.Writer
        do {
            writer = try Journal.Writer(journal)
        } catch {
            return Receipt(moved: 0, movedBytes: 0, requested: selection.count,
                           errors: ["Cannot open the activity log. No files moved. \(error.localizedDescription)"])
        }
        if let app = review.app, let catalog = review.catalog {
            do {
                let allowed = Set(try catalog.related(to: app) + [app.url])
                guard selection.isSubset(of: allowed) else {
                    throw ReviewIssue("Related files have changed. Scan again.")
                }
            } catch {
                try writer.append(writer.label(for: app.url), "Blocked", kind: .application, error: error.localizedDescription)
                throw error
            }
        }

        var active = review.activeIDs()
        var refreshActive = ContinuousClock.now + .seconds(1)
        var moved = 0
        var movedBytes: Int64 = 0
        var errors: [String] = []
        var nextUpdate = ContinuousClock.now + .milliseconds(125)
        var processed = 0
        progress(0, 0)
        defer { progress(processed, movedBytes) }
        for candidate in items {
            let now = ContinuousClock.now
            if now >= nextUpdate {
                progress(processed, movedBytes)
                nextUpdate = now + .milliseconds(125)
            }
            processed += 1
            let url = candidate.url
            let label = writer.label(for: url)
            do {
                // Refuse to move even one file if its intent cannot be logged.
                try writer.append(label, "Confirmed", kind: candidate.kind)
            } catch {
                errors.append("Cannot write to the log. Operation stopped. \(error.localizedDescription)")
                break
            }
            let failure: String?
            do {
                if [.cache, .systemCache, .temporary, .log, .orphan].contains(candidate.kind) {
                    if ContinuousClock.now >= refreshActive {
                        active = review.activeIDs()
                        refreshActive = ContinuousClock.now + .seconds(1)
                    }
                    if url.pathComponents.contains(where: { Scanner.excluded($0.lowercased(), active: active) }) {
                        throw ReviewIssue("This app is in use. Quit it and scan again.")
                    }
                }
                if candidate.kind == .orphan {
                    guard let filter = try review.orphans?.currentFilter(), filter(url) else {
                        throw ReviewIssue("Preferences may be in use. Scan again.")
                    }
                }
                if candidate.kind == .application, let app = review.app {
                    try review.catalog?.validate(app)
                } else if let app = review.app, let catalog = review.catalog {
                    try catalog.validateRemovalOfRelatedFiles(for: app)
                }
                try candidate.recheck()
                try writer.verify()
                try review.moveVerified(candidate, using: move)
                failure = nil
                moved += 1
                movedBytes += candidate.bytes
            } catch {
                failure = error.localizedDescription
                errors.append("\(url.lastPathComponent) — \(error.localizedDescription)")
            }
            do {
                try writer.append(label, failure == nil ? "Moved to Trash" : "Not moved",
                                  kind: candidate.kind, error: failure)
            } catch {
                errors.append("Could not record the outcome. Operation stopped. \(error.localizedDescription)")
                break
            }
            // Never remove related data if the app could not be moved.
            if failure != nil && candidate.kind == .application { break }
        }
        return Receipt(moved: moved, movedBytes: movedBytes, requested: selection.count, errors: errors)
    }
}
