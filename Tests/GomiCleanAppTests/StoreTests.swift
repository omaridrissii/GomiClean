import Foundation
import Testing
@testable import GomiClean
@testable import GomiCleanCore

@MainActor
struct StoreTests {
    private func settle(_ store: Store) async throws {
        let start = ContinuousClock.now
        while store.job != nil {
            if ContinuousClock.now - start > .seconds(10) { throw CocoaError(.fileReadUnknown) }
            try await Task.sleep(for: .milliseconds(5))
        }
    }

    @Test func cancelRescanAndDoubleConfirmation() async throws {
        let root = URL(fileURLWithPath: "/private/tmp/GomiCleanFlow-\(UUID().uuidString)")
        let files = FileManager.default
        try files.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? files.removeItem(at: root) }
        for path in ["Library/Caches", "Library/Logs", "Library/Preferences", "Downloads", "Apps", "Temp", "System"] {
            try files.createDirectory(at: root.appendingPathComponent(path), withIntermediateDirectories: true)
        }
        let file = root.appendingPathComponent("Library/Caches/item.cache")
        try Data([1]).write(to: file)
        try files.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -900_000)], ofItemAtPath: file.path)
        let engine = SmartScan(home: root, systemCaches: root.appendingPathComponent("System"),
                               temporary: root.appendingPathComponent("Temp"), applications: root.appendingPathComponent("Apps"))
        let store = Store()
        store.scan(using: engine)
        store.cancel()
        try await settle(store)
        #expect(store.phase == .ready && store.plan == nil)
        for _ in 0..<2 {
            store.scan(using: engine)
            #expect(store.phase == .scanning && !store.canNavigate)
            try await settle(store)
            #expect(store.phase == .summary)
            #expect(store.plan?.selected == [file])
        }
        let trash = Trash(journal: Journal(directory: root.appendingPathComponent("Log"))) { url in
            guard url == file else { throw CocoaError(.fileNoSuchFile) }
            try FileManager.default.moveItem(at: url, to: root.appendingPathComponent("Moved"))
        }
        store.cleanNow(using: trash)
        store.cleanNow(using: trash)
        store.cancel()
        try await settle(store)
        #expect(store.receipt?.moved == 1 && store.receipt?.errors.isEmpty == true)
        #expect(store.notice == nil && store.phase == .finished)
    }

    @Test func defaultsAndGuardedNavigation() throws {
        let key = "test.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: key))
        defer { defaults.removePersistentDomain(forName: key) }
        let options = Accessories(defaults: defaults)
        #expect(options.redactPaths && !options.monitorEnabled && options.menuEnabled)
        options.menuEnabled = false
        #expect(!Accessories(defaults: defaults).menuEnabled)
        let store = Store()
        store.selection = [URL(fileURLWithPath: "/private/tmp/fixture")]
        #expect(!store.canNavigate)
    }
}
