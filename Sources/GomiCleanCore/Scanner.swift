import AppKit
import Darwin
import Foundation

public struct Scanner: Sendable {
    private let home: URL
    private let activeIDs: @Sendable () -> Set<String>

    public init() {
        self.init(home: FileManager.default.homeDirectoryForCurrentUser, activeIDs: Self.runningIDs)
    }

    static func runningIDs() -> Set<String> {
        Set(NSWorkspace.shared.runningApplications.compactMap { $0.bundleIdentifier?.lowercased() })
    }

    init(home: URL, activeIDs: @escaping @Sendable () -> Set<String> = { [] }) {
        self.home = home.standardized
        self.activeIDs = activeIDs
    }

    public func cleanup(progress: @Sendable (Int) -> Void = { _ in }) throws -> Review {
        let library = home.appendingPathComponent("Library")
        return try scan([(library.appendingPathComponent("Caches"), .cache),
                         (library.appendingPathComponent("Logs"), .log)],
                        threshold: 1) { count, _ in
            if count.isMultiple(of: 1000) { progress(count) }
        }
    }

    public func large(in folder: URL, minimumBytes: Int64,
                      progress: @Sendable (Int) -> Void = { _ in }) throws -> Review {
        let root = try personalFolder(folder)
        guard minimumBytes > 0 else { throw ReviewIssue("The size threshold must be positive.") }
        return try scan([(root, .large)], threshold: minimumBytes) { count, _ in
            if count.isMultiple(of: 1000) { progress(count) }
        }
    }

    func personalFolder(_ folder: URL) throws -> URL {
        let root = folder.standardized
        let prefix = home.pathComponents
        let parts = root.pathComponents
        let relative = parts.dropFirst(prefix.count)
        guard root.isFileURL, parts.starts(with: prefix), !relative.isEmpty,
              !["library", "applications"].contains(relative.first?.lowercased() ?? "") else {
            throw ReviewIssue("Choose a folder inside your home folder, excluding Library and Applications.")
        }

        var path = home
        for part in relative {
            path.appendPathComponent(part)
            let stamp = try Stamp(path)
            let values = try path.resourceValues(forKeys: [.isPackageKey, .isHiddenKey, .isVolumeKey])
            guard !part.hasPrefix("."), stamp.isDirectory, values.isPackage == false,
                  values.isHidden == false, values.isVolume != true else {
                throw ReviewIssue("Choose a visible folder outside packages and mounted volumes.")
            }
        }
        return root
    }

    /// The caller receives inexpensive cumulative counters, never a copy of the results in progress.
    func scan(_ sources: [(URL, Kind)], threshold: Int64, accepts: (URL) -> Bool = { _ in true },
              progress: (Int, Int64) -> Void) throws -> Review {
        let now = Date()
        let active = activeIDs()
        let manager = FileManager.default
        var items: [Candidate] = []
        var visited = 0
        var bytes: Int64 = 0
        var issues: [String] = []
        func report(_ url: URL, _ error: Error) {
            if issues.count < 20 { issues.append("\(url.path) — \(error.localizedDescription)") }
        }
        for (base, kind) in sources {
            let startCount = items.count
            let startVisited = visited
            try Task.checkCancellation()
            let root: Stamp
            do {
                root = try Stamp(base)
                guard root.isDirectory, kind != .temporary || root.owner == getuid() else {
                    throw ReviewIssue("Invalid path.")
                }
            } catch {
                report(base, error)
                continue
            }
            var options: FileManager.DirectoryEnumerationOptions = [.skipsHiddenFiles, .skipsPackageDescendants]
            if kind == .orphan { options.insert(.skipsSubdirectoryDescendants) }
            guard let files = manager.enumerator(
                at: base, includingPropertiesForKeys: [], options: options,
                errorHandler: { url, error in report(url, error); return true }
            ) else {
                report(base, ReviewIssue("Folder inaccessible."))
                continue
            }
            let cutoff = now.addingTimeInterval(-86_400 * (kind == .log || kind == .orphan ? 30 : 7))
            while let url = files.nextObject() as? URL {
                try Task.checkCancellation()
                visited += 1
                if visited.isMultiple(of: 100) { progress(visited, bytes) }
                if visited - startVisited > 250_000 || items.count - startCount >= 5000 {
                    issues.append("\(base.lastPathComponent) — reached the limit of 250,000 items checked or 5,000 results.")
                    break
                }
                autoreleasepool {
                    do {
                        // Reject by type, owner, age and size before asking Foundation
                        // for more expensive alias and cloud metadata.
                        var info = stat()
                        guard lstat(url.path, &info) == 0 else {
                            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
                        }
                        let initial = Stamp(info)
                        if initial.isDirectory {
                            if initial.device != root.device ||
                                (kind != .large && Self.excluded(url.lastPathComponent.lowercased(), active: active)) {
                                files.skipDescendants()
                                return
                            }
                            do {
                                let values = try url.resourceValues(forKeys: [.isVolumeKey, .isUbiquitousItemKey])
                                if values.isVolume == true || values.isUbiquitousItem == true { files.skipDescendants() }
                            } catch {
                                files.skipDescendants()
                                throw error
                            }
                            return
                        }
                        guard initial.isRegular, initial.device == root.device, initial.owner == getuid(),
                              initial.links == 1, initial.size >= threshold,
                              kind == .large || initial.modified <= cutoff else { return }
                        let name = url.lastPathComponent.lowercased()
                        guard kind == .large || !Self.excluded(name, active: active),
                              Self.matches(name, kind: kind), accepts(url) else { return }
                        let values = try url.resourceValues(forKeys: [.isAliasFileKey, .isUbiquitousItemKey])
                        guard values.isAliasFile != true, values.isUbiquitousItem != true else { return }
                        let stamp = try Stamp(url)
                        guard stamp == initial else { return }
                        items.append(Candidate(url, kind, stamp))
                        bytes += stamp.size
                    } catch { report(url, error) }
                }
            }
        }
        try Task.checkCancellation()
        progress(visited, bytes)
        return Review(items: items.sorted { $0.bytes > $1.bytes }, issues: issues, activeIDs: activeIDs)
    }

    /// Test a complete path component and its dotted prefixes, so an active
    /// com.example.Reader also protects com.example.Reader.log and its helpers.
    static func excluded(_ name: String, active: Set<String>) -> Bool {
        if name == "apple" || name.hasPrefix("com.apple.") || name.hasPrefix("group.com.apple.") ||
            name.hasPrefix("io.github.omaridrissii.gomiclean") || name.hasPrefix("io.github.omaridrissii.tersivo") { return true }
        if active.contains(name) { return true }
        var component = name[...]
        while let dot = component.lastIndex(of: ".") {
            component = component[..<dot]
            if active.contains(String(component)) { return true }
        }
        return false
    }

    private static func matches(_ name: String, kind: Kind) -> Bool {
        switch kind {
        case .cache, .systemCache: !protectedSuffixes.contains(where: name.hasSuffix)
        case .temporary: name.hasSuffix(".tmp") || name.hasSuffix(".temp")
        case .log: name.hasSuffix(".log") || name.hasSuffix(".log.gz")
        case .orphan: name.hasSuffix(".plist")
        case .large: true
        default: false
        }
    }

    private static let protectedSuffixes = [".db", ".sqlite", ".sqlite3", "-wal", "-shm",
                                             "-journal", ".lock", ".plist", ".keychain", ".partial"]
}
