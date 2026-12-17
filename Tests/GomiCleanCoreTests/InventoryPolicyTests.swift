import Foundation
import Testing
@testable import GomiCleanCore

/// All app roots, process changes, and moves are simulated inside a fresh fixture.
final class InventoryPolicyTests: Sendable {
    private let root: URL
    private let appID = "org.example.Sketch"
    private var files: FileManager { .default }
    private var home: URL { path("Home") }
    private var global: URL { path("Global") }
    private var catalog: AppCatalog { AppCatalog(home: home, applications: global) { [] } }

    init() throws {
        root = URL(fileURLWithPath: "/private/tmp/GomiCleanInventory-\(UUID().uuidString)")
        try files.createDirectory(at: root, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        for folder in ["Global", "Home/Library/Caches", "Home/Library/Logs", "Home/Library/Preferences",
                       "Home/Downloads", "Shared", "Temp", "Staging"] {
            try files.createDirectory(at: path(folder), withIntermediateDirectories: true)
        }
    }

    deinit { try? files.removeItem(at: root) }

    @Test func unreadableBundleSkipsOnlyOrphanStage() async throws {
        let cache = try oldFile("Home/Library/Caches/tile.cache")
        let log = try oldFile("Home/Library/Logs/old.log")
        try oldFile("Home/Library/Preferences/\(appID).plist")
        try oldFile("Global/Vendor/Unreadable.app/Contents/Info.plist")

        let result = try await scan()
        #expect(Set(result.review.items.map(\.url)) == [cache, log])
        #expect(result.suggested == [cache, log])
        #expect(result.review.issues.contains { $0.contains("inventory") })
        #expect(result.metrics.cpuPercent == 25)
    }

    @Test func optionalAndUnverifiableApplicationRootsAreDistinct() async throws {
        let preference = try oldFile("Home/Library/Preferences/\(appID).plist")
        let complete = try await scan()
        #expect(complete.review.items.map(\.url) == [preference])
        #expect(complete.review.issues.isEmpty)

        // Redirect the optional user root. This must not be treated as an absent directory.
        try files.createSymbolicLink(at: path("Home/Applications"), withDestinationURL: path("Staging"))
        let redirected = try await scan()
        #expect(redirected.review.items.isEmpty)
        #expect(!redirected.review.issues.isEmpty)

        try files.moveItem(at: path("Home/Applications"), to: path("Disabled"))
        try files.moveItem(at: global, to: path("Unavailable"))
        let missing = try await scan()
        #expect(missing.review.items.isEmpty)
        #expect(!missing.review.issues.isEmpty)
    }

    @Test func ambiguousInventoryAfterPreviewPreservesSelectedPreference() async throws {
        let preference = try oldFile("Home/Library/Preferences/\(appID).plist")
        let result = try await scan()
        try files.createSymbolicLink(at: path("Global/Sketch.app"), withDestinationURL: path("Staging"))
        let receipt = try mover().execute(result.review, selection: [preference], confirmed: true)
        #expect(receipt.moved == 0)
        #expect(!receipt.errors.isEmpty)
        #expect(files.fileExists(atPath: preference.path))
    }

    @Test func duplicateHelpersAndRegisteredParentsProtectPreferences() async throws {
        try install(appID + ".Helper", at: "Global/Helper.app")
        try install(appID.lowercased() + ".helper", at: "Home/Applications/Helper.app")
        let apps = try catalog.discover()
        #expect(apps.count == 2)
        #expect(apps.allSatisfy { $0.blockedReason != nil })
        for id in [appID, appID + ".Helper", "org.example.Editor.Tool"] {
            try oldFile("Home/Library/Preferences/\(id).plist")
        }
        let other = try oldFile("Home/Library/Preferences/org.example.Sketchbook.plist")
        let result = try await scan(registered: { $0 == "org.example.Editor" })
        #expect(result.review.items.map(\.url) == [other])
        #expect(result.suggested.isEmpty)
    }

    @Test func newlyRunningHelperProtectsAppAndReviewedCaches() async throws {
        let cache = try oldFile("Home/Library/Caches/\(appID)/thumb.cache")
        let signal = path("Running")
        let id = appID
        try install(id, at: "Global/Sketch.app")
        let active: @Sendable () -> Set<String> = {
            FileManager.default.fileExists(atPath: signal.path) ? [id.uppercased() + ".Helper"] : []
        }
        let catalog = AppCatalog(home: home, applications: global) { active().map { ($0, nil) } }
        let app = try #require(catalog.discover().first)
        let result = try await scan(active: active)
        try #require(result.suggested == [cache])
        try Data().write(to: signal)

        #expect(throws: (any Error).self) { try catalog.validate(app) }
        let receipt = try mover().execute(result.review, selection: [cache], confirmed: true)
        #expect(receipt.moved == 0)
        #expect(files.fileExists(atPath: cache.path))
        let rescanned = try await scan(active: active)
        #expect(rescanned.review.items.isEmpty)
    }

    @Test func reinstallAfterAppMovePreservesSettings() throws {
        try install(appID, at: "Global/Sketch.app")
        let preference = try oldFile("Home/Library/Preferences/\(appID).plist")
        let app = try #require(catalog.discover().first)
        let review = try catalog.preview(app)
        let trash = mover { [self] source in
            if source == app.url { try install(appID, at: "Global/Replacement.app") }
        }
        let receipt = try trash.execute(review, selection: [app.url, preference], confirmed: true)
        #expect(receipt.moved == 1)
        #expect(!receipt.errors.isEmpty)
        #expect(files.fileExists(atPath: preference.path))
    }

    private func scan(active: @escaping @Sendable () -> Set<String> = { [] },
                      registered: @escaping @Sendable (String) -> Bool = { _ in false }) async throws -> SmartReport {
        try await SmartScan(home: home, systemCaches: path("Shared"), temporary: path("Temp"),
                            applications: global, activeIDs: active, registered: registered,
                            metrics: { SystemMetrics(cpuPercent: 25) }).run()
    }

    private func mover(after: @escaping @Sendable (URL) throws -> Void = { _ in }) -> Trash {
        Trash(journal: Journal(directory: path("Audit"))) { [self] source in
            guard source.path.hasPrefix(root.path + "/") else { throw CocoaError(.fileWriteNoPermission) }
            try files.moveItem(at: source, to: path("Staging/" + source.lastPathComponent))
            try after(source)
        }
    }

    private func path(_ relative: String) -> URL { root.appendingPathComponent(relative) }

    @discardableResult
    private func oldFile(_ relative: String) throws -> URL {
        let url = path(relative)
        try files.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data([1]).write(to: url, options: .withoutOverwriting)
        try files.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -60 * 86400)], ofItemAtPath: url.path)
        return url
    }

    private func install(_ id: String, at folder: String) throws {
        let data = try PropertyListSerialization.data(fromPropertyList: [
            "CFBundlePackageType": "APPL", "CFBundleIdentifier": id
        ], format: .binary, options: 0)
        let url = try oldFile(folder + "/Contents/Info.plist")
        try data.write(to: url)
    }
}
