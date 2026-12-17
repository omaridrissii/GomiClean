import AppKit
import Darwin
import Foundation

public struct InstalledApp: Identifiable, Hashable, Sendable {
    public let url: URL
    public let name: String
    public let bundleID: String
    public let version: String
    public let blockedReason: String?
    public var id: URL { url }
}

/// Read-only inventory. The caller still needs to snapshot each selected file
/// and obtain confirmation before sending anything to the Trash.
public struct AppCatalog: Sendable {
    typealias Running = (id: String?, url: URL?)
    private let home: URL
    private let applications: URL
    private let running: @Sendable () -> [Running]

    public init(
        home: URL = FileManager.default.homeDirectoryForCurrentUser,
        applications: URL = URL(fileURLWithPath: "/Applications")
    ) {
        self.init(home: home, applications: applications) {
            NSWorkspace.shared.runningApplications.map { ($0.bundleIdentifier, $0.bundleURL) }
        }
    }

    init(home: URL, applications: URL, running: @escaping @Sendable () -> [Running]) {
        self.home = home
        self.applications = applications
        self.running = running
    }

    public func discover() throws -> [InstalledApp] {
        let roots = [applications, home.appendingPathComponent("Applications")]
        var entries: [(url: URL, id: String, version: String)] = []
        var counts: [String: Int] = [:]
        var visited = Set<String>()

        for root in roots where isDirectory(root) {
            for url in try bundles(in: root) where visited.insert(url.path).inserted {
                try Task.checkCancellation()
                let info = readInfo(at: url)
                let id = info?["CFBundleIdentifier"] as? String ?? ""
                let version = info?["CFBundleShortVersionString"] as? String
                    ?? info?["CFBundleVersion"] as? String ?? "—"
                entries.append((url, id, version))
                counts[id.lowercased(), default: 0] += 1
            }
        }

        let active = running()
        let activeIDs = Set(active.compactMap { $0.id?.lowercased() })
        let activePaths = active.compactMap { $0.url?.standardizedFileURL.path.lowercased() }
        return entries.map { entry in
            let key = entry.id.lowercased()
            let path = entry.url.standardizedFileURL.path.lowercased()
            let valid = validID(entry.id)
            let reason: String?
            if !valid {
                reason = "Unreadable bundle or invalid identifier."
            } else if key == "com.apple" || key.hasPrefix("com.apple.") {
                reason = "Apple apps are protected."
            } else if key == "io.github.omaridrissii.gomiclean" || key == "io.github.omaridrissii.tersivo" {
                reason = "This version of the app is protected."
            } else if counts[key, default: 0] > 1 {
                reason = "Multiple copies share this identifier."
            } else if activeIDs.contains(key) || activePaths.contains(where: {
                $0 == path || $0.hasPrefix(path + "/")
            }) {
                reason = "Quit the app and its processes, then refresh the list."
            } else {
                reason = nil
            }

            return InstalledApp(
                url: entry.url,
                name: displayText(entry.url.deletingPathExtension().lastPathComponent),
                bundleID: valid ? entry.id : "",
                version: displayText(entry.version),
                blockedReason: reason
            )
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// Rebuild the inventory so a newly opened, replaced or duplicated app
    /// cannot reuse eligibility from a previous scan.
    public func validate(_ app: InstalledApp) throws {
        guard let current = try discover().first(where: { $0.url == app.url }) else {
            throw CatalogError("This app is no longer available. Refresh the list.")
        }
        if let reason = current.blockedReason { throw CatalogError(reason) }
        guard current == app else {
            throw CatalogError("The app has changed. Refresh the list.")
        }
    }

    /// Only direct, exact ID matches. No vendor prefixes, group containers,
    /// wildcard matching or search based on an app's display name.
    public func related(to app: InstalledApp) throws -> [URL] {
        try validate(app)
        let library = home.appendingPathComponent("Library")
        guard isDirectory(library) else { return [] }
        let locations = [
            ("Caches", ""),
            ("Logs", ""),
            ("Preferences", ".plist"),
            ("Saved Application State", ".savedState"),
            ("Application Support", "")
        ]
        return locations.compactMap { folder, suffix in
            let parent = library.appendingPathComponent(folder)
            guard isDirectory(parent) else { return nil }
            let name = app.bundleID + suffix
            let candidate = parent.appendingPathComponent(name)
            guard let attrs = try? FileManager.default.attributesOfItem(atPath: candidate.path),
                  let kind = attrs[.type] as? FileAttributeType,
                  kind == (suffix == ".plist" ? .typeRegular : .typeDirectory),
                  let values = try? candidate.resourceValues(forKeys: [.nameKey, .isAliasFileKey]),
                  values.name == name, values.isAliasFile != true else { return nil }
            if kind == .typeRegular && (attrs[.referenceCount] as? Int) != 1 { return nil }
            return candidate
        }
    }

    private func bundles(in root: URL, nested: Bool = false) throws -> [URL] {
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey, .isPackageKey]
        let children = try FileManager.default.contentsOfDirectory(
            at: root, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles]
        )
        var result: [URL] = []
        for url in children {
            try Task.checkCancellation()
            guard let values = try? url.resourceValues(forKeys: keys),
                  values.isDirectory == true, values.isSymbolicLink == false else { continue }
            if url.pathExtension.lowercased() == "app" {
                result.append(url)
            } else if !nested, values.isPackage == false {
                do { result += try bundles(in: url, nested: true) }
                catch is CocoaError { continue } // Unreadable vendor folder.
            }
        }
        return result
    }

    private func isDirectory(_ url: URL) -> Bool {
        let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
        return attrs?[.type] as? FileAttributeType == .typeDirectory
    }

    /// Read a fresh, bounded plist. Bundle(url:) can cache stale metadata.
    private func readInfo(at url: URL) -> [String: Any]? {
        let info = url.appendingPathComponent("Contents/Info.plist")
        let fd = open(info.path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW_ANY | O_NONBLOCK)
        guard fd >= 0 else { return nil }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? handle.close() }
        var metadata = stat()
        let limit = 4 * 1024 * 1024
        guard fstat(fd, &metadata) == 0, metadata.st_mode & S_IFMT == S_IFREG,
              metadata.st_size > 0, metadata.st_size <= limit,
              let data = try? handle.read(upToCount: limit + 1), data.count <= limit,
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil)
                  as? [String: Any], plist["CFBundlePackageType"] as? String == "APPL"
        else { return nil }
        return plist
    }

    private func validID(_ id: String) -> Bool {
        id.utf8.count <= 240 && id.wholeMatch(of: /[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)+/) != nil
    }

    private func displayText(_ text: String) -> String {
        String(text.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) }.prefix(128))
    }

    private struct CatalogError: LocalizedError {
        let errorDescription: String?
        init(_ text: String) { errorDescription = text }
    }
}
