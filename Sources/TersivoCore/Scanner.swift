import AppKit
import Darwin
import Foundation

public struct Scanner: Sendable {
    private let home: URL
    private let activeIDs: @Sendable () -> Set<String>

    public init() {
        self.init(home: FileManager.default.homeDirectoryForCurrentUser) {
            Set(NSWorkspace.shared.runningApplications.compactMap { $0.bundleIdentifier?.lowercased() })
        }
    }

    init(home: URL, activeIDs: @escaping @Sendable () -> Set<String> = { [] }) {
        self.home = home.standardized
        self.activeIDs = activeIDs
    }

    public func cleanup(progress: @Sendable (Int) -> Void = { _ in }) throws -> Review {
        let library = home.appendingPathComponent("Library")
        return try scan([(library.appendingPathComponent("Caches"), .cache),
                         (library.appendingPathComponent("Logs"), .log)],
                        threshold: 1, progress: progress)
    }

    public func large(in folder: URL, minimumBytes: Int64,
                      progress: @Sendable (Int) -> Void = { _ in }) throws -> Review {
        let root = folder.standardized
        let prefix = home.pathComponents
        let parts = root.pathComponents
        let relative = parts.dropFirst(prefix.count)
        guard root.isFileURL, parts.starts(with: prefix), !relative.isEmpty,
              !["library", "applications"].contains(relative.first?.lowercased() ?? ""),
              minimumBytes > 0 else {
            throw ReviewIssue("Scegli una sottocartella personale, esclusi Libreria e Applicazioni.")
        }

        var path = home
        for part in relative {
            path.appendPathComponent(part)
            let stamp = try Stamp(path)
            let values = try path.resourceValues(forKeys: [.isPackageKey, .isHiddenKey, .isVolumeKey])
            guard !part.hasPrefix("."), stamp.isDirectory, values.isPackage == false,
                  values.isHidden == false, values.isVolume != true else {
                throw ReviewIssue("Scegli una cartella visibile al di fuori di pacchetti e volumi montati.")
            }
        }
        return try scan([(root, .large)], threshold: minimumBytes, progress: progress)
    }

    private func scan(_ sources: [(URL, Kind)], threshold: Int64,
                      progress: @Sendable (Int) -> Void) throws -> Review {
        let now = Date()
        let active = activeIDs()
        let manager = FileManager.default
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey,
            .isAliasFileKey, .fileSizeKey, .contentModificationDateKey, .isVolumeKey, .isUbiquitousItemKey]
        var items: [Candidate] = []
        var visited = 0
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
                guard root.isDirectory else { throw ReviewIssue("Percorso non valido.") }
            } catch {
                report(base, error)
                continue
            }
            guard let files = manager.enumerator(
                at: base, includingPropertiesForKeys: Array(keys),
                options: [.skipsHiddenFiles, .skipsPackageDescendants],
                errorHandler: { url, error in report(url, error); return true }
            ) else {
                report(base, ReviewIssue("Cartella non accessibile."))
                continue
            }
            let cutoff = now.addingTimeInterval(-86_400 * (kind == .log ? 30 : 7))
            while let url = files.nextObject() as? URL {
                try Task.checkCancellation()
                visited += 1
                if visited.isMultiple(of: 1000) { progress(visited) }
                if visited - startVisited > 250_000 || items.count - startCount >= 5000 {
                    issues.append("\(base.lastPathComponent) — raggiunto il limite di 250.000 elementi esaminati o 5.000 risultati.")
                    break
                }
                autoreleasepool {
                    do {
                        let values = try url.resourceValues(forKeys: keys)
                        let name = url.lastPathComponent.lowercased()
                        let excluded = kind != .large && (name.hasPrefix("com.apple.") ||
                            name == "apple" || active.contains(name))
                        if excluded || values.isSymbolicLink != false || values.isVolume == true {
                            if values.isDirectory == true { files.skipDescendants() }
                            return
                        }
                        guard values.isRegularFile == true, values.isAliasFile != true,
                              values.isUbiquitousItem != true, Int64(values.fileSize ?? 0) >= threshold,
                              kind == .large || (values.contentModificationDate ?? now) <= cutoff,
                              kind != .log || name.hasSuffix(".log") || name.hasSuffix(".log.gz"),
                              kind != .cache || !Self.protectedSuffixes.contains(where: name.hasSuffix)
                        else { return }
                        let stamp = try Stamp(url)
                        guard stamp.device == root.device, stamp.owner == getuid(), stamp.isRegular,
                              stamp.links == 1, stamp.size >= threshold,
                              kind == .large || stamp.modified <= cutoff else { return }
                        items.append(Candidate(url, kind, stamp))
                    } catch { report(url, error) }
                }
            }
        }
        try Task.checkCancellation()
        return Review(items: items.sorted { $0.bytes > $1.bytes }, issues: issues, activeIDs: activeIDs)
    }

    private static let protectedSuffixes = [".db", ".sqlite", ".sqlite3", "-wal", "-shm",
                                             "-journal", ".lock", ".plist", ".keychain", ".partial"]
}
