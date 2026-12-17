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

    public init() {
        self.init(directory: FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Tersivo"))
    }

    init(directory: URL) {
        file = directory.appendingPathComponent("Operations.jsonl")
    }

    private func handle(writing: Bool) throws -> FileHandle {
        if writing {
            let folder = file.deletingLastPathComponent()
            if !FileManager.default.fileExists(atPath: folder.path) {
                guard try Stamp(folder.deletingLastPathComponent()).isDirectory,
                      mkdir(folder.path, 0o700) == 0 else {
                    throw ReviewIssue("Impossibile creare la cartella del registro.")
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
            throw ReviewIssue("Il registro non è un file privato dell’utente.")
        }
        return FileHandle(fileDescriptor: fd, closeOnDealloc: true)
    }

    func append(_ url: URL, _ outcome: String, _ detail: String = "") throws {
        let handle = try handle(writing: true)
        defer { try? handle.close() }
        var data = try JSONEncoder().encode(LogEntry(id: UUID(), date: Date(), path: url.path,
                                                      outcome: outcome, detail: detail))
        data.append(10)
        try handle.write(contentsOf: data)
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

    public init() {
        self.init(journal: Journal()) {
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
        guard confirmed, !items.isEmpty, items.count == selection.count else {
            throw ReviewIssue("Selezione assente, non valida o non confermata.")
        }
        if let app = review.app {
            guard items.first?.url == app.url, let catalog = review.catalog else {
                throw ReviewIssue("Per rimuovere i residui seleziona anche l’app.")
            }
            do {
                let allowed = Set(try catalog.related(to: app) + [app.url])
                guard selection.isSubset(of: allowed) else {
                    throw ReviewIssue("I file correlati sono cambiati. Ripeti l’analisi.")
                }
            } catch {
                try journal.append(app.url, "Bloccato", error.localizedDescription)
                throw error
            }
        }

        var active = review.activeIDs()
        var refreshActive = ContinuousClock.now + .seconds(1)
        var orphanFilter: (@Sendable (URL) -> Bool)?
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
            do {
                // Refuse to move even one file if its intent cannot be logged.
                try journal.append(url, "Confermato", candidate.kind.rawValue)
            } catch {
                errors.append("Registro non scrivibile. Operazione interrotta. \(error.localizedDescription)")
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
                        throw ReviewIssue("L’app è in uso. Chiudila e ripeti la scansione.")
                    }
                }
                if candidate.kind == .orphan {
                    if orphanFilter == nil { orphanFilter = try review.orphans?.currentFilter() }
                    guard orphanFilter?(url) == true else {
                        throw ReviewIssue("Preferenze potenzialmente in uso. Ripeti la scansione.")
                    }
                }
                try candidate.recheck()
                if candidate.kind == .application, let app = review.app {
                    try review.catalog?.validate(app)
                }
                try move(url)
                failure = nil
                moved += 1
                movedBytes += candidate.bytes
            } catch {
                failure = error.localizedDescription
                errors.append("\(url.lastPathComponent) — \(error.localizedDescription)")
            }
            do {
                try journal.append(url, failure == nil ? "Nel Cestino" : "Non spostato", failure ?? "")
            } catch {
                errors.append("Esito non registrato. Operazione interrotta. \(error.localizedDescription)")
                break
            }
            // Never remove related data if the app could not be moved.
            if failure != nil && candidate.kind == .application { break }
        }
        return Receipt(moved: moved, movedBytes: movedBytes, requested: selection.count, errors: errors)
    }
}
