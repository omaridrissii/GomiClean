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

/// A helper can still use its host's settings. Protect dotted parent IDs,
/// stopping before two-component vendor namespaces such as org.example.
enum BundleIDs {
    static func protected(_ ids: some Sequence<String>) -> Set<String> {
        var result = Set<String>()
        for id in ids where !id.isEmpty {
            let key = id.lowercased()
            result.insert(key)
            var components = key.split(separator: ".")
            while components.count > 3 {
                components.removeLast()
                result.insert(components.joined(separator: "."))
            }
        }
        return result
    }

    static func matches(_ name: String, protected: Set<String>) -> Bool {
        if protected.contains(name) { return true }
        var component = name[...]
        while let dot = component.lastIndex(of: ".") {
            component = component[..<dot]
            if protected.contains(String(component)) { return true }
        }
        return false
    }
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
        try inventory(strict: false)
    }

    /// Browsing can still show readable bundles. Inferring absence needs
    /// stronger evidence, so a single gap disables the entire orphan stage.
    func verifiedIdentifiers() throws -> Set<String> {
        do {
            return BundleIDs.protected(try inventory(strict: true).map(\.bundleID))
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw CatalogError("The app inventory is incomplete. Possible leftovers were skipped. \(error.localizedDescription)")
        }
    }

    private func inventory(strict: Bool) throws -> [InstalledApp] {
        let userApps = home.appendingPathComponent("Applications")
        var entries: [(url: URL, id: String, version: String)] = []
        var counts: [String: Int] = [:]
        var visited = Set<String>()

        for root in [applications, userApps] {
            try Task.checkCancellation()
            do {
                guard try Stamp(root).isDirectory else { throw CatalogError("Invalid app folder at \(root.path).") }
            } catch let error as POSIXError where error.code == .ENOENT && root == userApps {
                continue // ~/Applications is optional. Permission errors and links are not absence.
            } catch {
                if strict { throw CatalogError("Cannot verify \(root.path).") }
                continue
            }
            for url in try bundles(in: root, strict: strict) where visited.insert(url.path).inserted {
                try Task.checkCancellation()
                let info = readInfo(at: url)
                let id = info?["CFBundleIdentifier"] as? String ?? ""
                if strict && !validID(id) { throw CatalogError("Cannot identify \(url.path).") }
                let version = info?["CFBundleShortVersionString"] as? String
                    ?? info?["CFBundleVersion"] as? String ?? "—"
                entries.append((url, id, version))
                counts[id.lowercased(), default: 0] += 1
            }
        }

        let active = running()
        let activeIDs = BundleIDs.protected(active.compactMap(\.id))
        let activePaths = active.compactMap { $0.url?.path.lowercased() }
        return entries.map { entry in
            let key = entry.id.lowercased()
            let path = entry.url.path.lowercased()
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
            } else if BundleIDs.matches(key, protected: activeIDs) || activePaths.contains(where: {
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

    /// After moving the app, a reinstall, another copy or a newly started
    /// helper must not lose its settings during the rest of the batch.
    func validateRemovalOfRelatedFiles(for app: InstalledApp) throws {
        let installed = try inventory(strict: true)
        let active = running()
        let protected = BundleIDs.protected(installed.map(\.bundleID) + active.compactMap(\.id))
        let path = app.url.path.lowercased()
        let runningInside = active.contains { process in
            guard let url = process.url?.path.lowercased() else { return false }
            return url == path || url.hasPrefix(path + "/")
        }
        guard !runningInside, !installed.contains(where: { $0.url == app.url }),
              !BundleIDs.matches(app.bundleID.lowercased(), protected: protected) else {
            throw CatalogError("An app or helper may still use these files. The related item was kept.")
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

    private func bundles(in root: URL, strict: Bool, nested: Bool = false) throws -> [URL] {
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey, .isPackageKey]
        let children = try FileManager.default.contentsOfDirectory(
            at: root, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles]
        )
        var result: [URL] = []
        for url in children {
            try Task.checkCancellation()
            guard let values = try? url.resourceValues(forKeys: keys),
                  values.isSymbolicLink == false, let directory = values.isDirectory else {
                if strict { throw CatalogError("Cannot verify \(url.path).") }
                continue
            }
            guard directory else {
                if strict && url.pathExtension.lowercased() == "app" {
                    throw CatalogError("Cannot verify \(url.path).")
                }
                continue
            }
            if url.pathExtension.lowercased() == "app" {
                result.append(url)
            } else if !nested, values.isPackage != true {
                do { result += try bundles(in: url, strict: strict, nested: true) }
                catch is CancellationError { throw CancellationError() }
                catch { if strict { throw error } }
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
