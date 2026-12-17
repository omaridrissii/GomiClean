import Foundation
import Testing
import os
@testable import GomiCleanCore

/// Swift Testing creates a fresh suite per test. Every location, including
/// the injected replacement for the Trash, is inside that test's directory.
final class SmartScanTests: Sendable {
    private let root: URL
    private var files: FileManager { .default }

    init() throws {
        let directory = URL(fileURLWithPath: "/private/tmp/GomiClean-Smart-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false,
                                                attributes: [.posixPermissions: 0o700])
        root = directory
        for path in ["Home/Library/Caches", "Home/Library/Logs", "Home/Library/Preferences",
                     "Home/Downloads", "Home/Applications", "Global", "SystemCaches", "Temp", "Staging"] {
            try files.createDirectory(at: url(path), withIntermediateDirectories: true)
        }
    }

    deinit { try? files.removeItem(at: root) }

    @Test func reportsOrderedStagesAndOnlySuggestsLowRiskItems() async throws {
        let cache = try put("Home/Library/Caches/org.example.Paint/thumb.cache", bytes: 11)
        let log = try put("Home/Library/Logs/org.example.Paint/old.log.gz", bytes: 12)
        let temp = try put("Temp/render.tmp", bytes: 13)
        try put("SystemCaches/org.example.Paint/tile.cache", bytes: 14)
        try put("Home/Library/Preferences/org.example.Brush.plist", bytes: 15)
        try put("Home/Downloads/video.mov", bytes: 500_000_000)
        try put("Home/Downloads/small.mov", bytes: 499_999_999)

        let events = OSAllocatedUnfairLock(initialState: [ScanProgress]())
        let result = try await scanner().run { event in events.withLock { $0.append(event) } }
        let updates = events.withLock { $0 }
        var stages: [ScanStage] = []
        for update in updates where update.stage != stages.last { stages.append(update.stage) }
        #expect(stages == [.caches, .logs, .temporary, .large, .orphans, .performance])
        for (previous, next) in zip(updates, updates.dropFirst()) {
            #expect(next.visited >= previous.visited)
            #expect(next.bytes >= previous.bytes)
        }
        #expect(result.review.issues.isEmpty)
        #expect(result.review.items.count == 6)
        #expect(Set(result.review.items.map(\.kind)) == [.cache, .log, .systemCache, .temporary, .large, .orphan])
        #expect(result.review.bytes == 500_000_065)
        #expect(updates.last?.bytes == result.review.bytes)
        #expect(result.suggested == [cache, log, temp])
        #expect(result.metrics.cpuPercent == 17)
        #expect(result.metrics.memoryUsed == 1_234_567)
        #expect(result.review.items.allSatisfy { files.fileExists(atPath: $0.url.path) })
    }

    @Test func sensitiveAndLargeFilesAreNeverSuggested() async throws {
        let safe = try put("Home/Library/Caches/org.example.Paint/palette.cache")
        for file in ["document.pdf", "state.sqlite", "state.sqlite.tmp", "vault.zip.cache",
                     "Credentials.cache", "secret.tmp", "token.cache", "backup/image.cache"] {
            try put("Home/Library/Caches/org.example.Paint/" + file)
        }
        try put("Home/Library/Logs/password.log")
        try put("Home/Library/Caches/org.example.Paint/huge.cache", bytes: 500_000_000)
        try put("Temp/project.pdf.tmp")
        try put("Temp/export.zip.tmp")
        try put("Temp/database.db.temp")
        let result = try await scanner().run { _ in }
        #expect(result.suggested == [safe])
    }

    @Test func editingGroupsRestoresOnlySuggestionsAndTracksManualBytes() async throws {
        let suggested = try put("Home/Library/Caches/org.example.Paint/tile.cache", bytes: 11)
        let sensitive = try put("Home/Library/Caches/org.example.Paint/secret.cache", bytes: 19)
        let orphan = try put("Home/Library/Preferences/org.example.Brush.plist", bytes: 13)
        let result = try await scanner().run()
        var plan = SmartPlan(result)
        #expect(plan.selected == [suggested])
        #expect(plan.selectedBytes == 11)
        #expect(plan.groups.first { $0.id == .cache }?.bytes == 30)
        plan.toggle(sensitive)
        plan.toggle(orphan)
        #expect(plan.count(in: .cache) == 2)
        #expect(plan.selectedBytes == 43)
        #expect(plan.manualCount == 2)
        plan.toggleGroup(.cache)
        #expect(plan.selected == [orphan])
        #expect(plan.selectedBytes == 13)
        #expect(plan.manualCount == 1)
        plan.clear()
        #expect(plan.selected.isEmpty)
        #expect(plan.manualCount == 0)
        #expect(plan.selectedBytes == 0)
        plan.toggleGroup(.cache)
        plan.toggleGroup(.orphan)
        #expect(plan.selected == [suggested])
        plan.toggle(orphan)
        plan.restoreSuggestions()
        #expect(plan.selected == [suggested])
        #expect(plan.selectedBytes == 11)
        #expect(plan.manualCount == 0)
    }

    @Test func skipsFreshFilesLinksActiveAppsAndProtectedPreferences() async throws {
        let orphan = try put("Home/Library/Preferences/org.example.Absent.plist")
        try install("org.example.Installed")
        for id in ["org.example.Installed", "org.example.Active", "org.example.Registered",
                   "com.apple.Calendar", "io.github.omaridrissii.GomiClean", "io.github.omaridrissii.Tersivo", "invalid", "org..bad"] {
            try put("Home/Library/Preferences/\(id).plist")
        }
        try put("Home/Library/Preferences/org.example.Fresh.plist", age: 29)
        try put("Home/Library/Caches/org.example.Active/icon.cache")
        try put("Home/Library/Caches/org.example.Paint/icon.cache", age: 6)
        try put("Home/Library/Logs/new.log", age: 29)
        try put("Temp/new.tmp", age: 6)
        try put("Temp/notes.txt")
        let linked = try put("Temp/linked.tmp")
        try files.linkItem(at: linked, to: url("Temp/second.tmp"))
        try files.createSymbolicLink(at: url("Temp/alias.tmp"), withDestinationURL: orphan)
        let result = try await scanner().run { _ in }
        #expect(result.review.items.map(\.url) == [orphan])
        #expect(result.suggested.isEmpty)
    }

    @Test func inaccessibleRootDoesNotDiscardOtherStages() async throws {
        let log = try put("Home/Library/Logs/old.log")
        try files.moveItem(at: url("Home/Downloads"), to: url("Elsewhere"))
        try put("Elsewhere/personal.mov", bytes: 500_000_001)
        try files.createSymbolicLink(at: url("Home/Downloads"), withDestinationURL: url("Elsewhere"))
        let result = try await scanner().run { _ in }
        #expect(!result.review.issues.isEmpty)
        #expect(result.review.items.map(\.url) == [log])
        #expect(result.metrics.cpuPercent == 17)
    }

    @Test func reinstallProtectsPreferencesEvenAfterManualSelection() async throws {
        let preference = try put("Home/Library/Preferences/org.example.Brush.plist")
        let result = try await scanner().run { _ in }
        try #require(result.review.items.first?.url == preference)
        try install("org.example.Brush")
        let receipt = try mover().execute(result.review, selection: [preference], confirmed: true)
        #expect(receipt.moved == 0)
        #expect(receipt.movedBytes == 0)
        #expect(!receipt.errors.isEmpty)
        #expect(files.fileExists(atPath: preference.path))
    }

    @Test func onlySuccessfulMovesContributeBytesAndUnselectedFilesStayPut() async throws {
        let moved = try put("Home/Library/Caches/org.example.Paint/thumb.cache", bytes: 19)
        let denied = try put("Home/Library/Logs/old.log", bytes: 33)
        let kept = try put("Temp/render.tmp", bytes: 47)
        let result = try await scanner().run { _ in }
        try #require(result.suggested == [moved, denied, kept])
        let selection = result.suggested.subtracting([kept])
        let trash = mover(denying: denied)
        #expect(throws: ReviewIssue.self) {
            try trash.execute(result.review, selection: selection, confirmed: false)
        }
        let updates = OSAllocatedUnfairLock(initialState: [(Int, Int64)]())
        let receipt = try trash.execute(result.review, selection: selection, confirmed: true) { count, bytes in
            updates.withLock { $0.append((count, bytes)) }
        }
        #expect(receipt.requested == 2)
        #expect(receipt.moved == 1)
        #expect(receipt.movedBytes == 19)
        #expect(receipt.errors.count == 1)
        let progress = updates.withLock { $0 }
        #expect(progress.last?.0 == 2)
        #expect(progress.last?.1 == receipt.movedBytes)
        #expect(progress.allSatisfy { $0.1 <= receipt.movedBytes })
        #expect(files.fileExists(atPath: denied.path))
        #expect(files.fileExists(atPath: kept.path))
        #expect(files.fileExists(atPath: url("Staging/thumb.cache").path))
    }

    @Test func cancellationBetweenStagesStopsTheScan() async throws {
        let engine = scanner()
        let events = OSAllocatedUnfairLock(initialState: [ScanStage]())
        let task = Task {
            try await engine.run { progress in
                events.withLock { $0.append(progress.stage) }
                if progress.stage == .logs { withUnsafeCurrentTask { $0?.cancel() } }
            }
        }
        await #expect(throws: CancellationError.self) { try await task.value }
        let stages = events.withLock { $0 }
        #expect(stages.contains(.logs))
        #expect(!stages.contains(.performance))
    }

    private func scanner() -> SmartScan {
        SmartScan(home: url("Home"), systemCaches: url("SystemCaches"), temporary: url("Temp"),
                  applications: url("Global"), activeIDs: { ["org.example.active"] },
                  registered: { $0.lowercased() == "org.example.registered" },
                  metrics: { SystemMetrics(cpuPercent: 17, memoryUsed: 1_234_567) })
    }

    private func mover(denying denied: URL? = nil) -> Trash {
        let prefix = root.path + "/"
        let staging = url("Staging")
        return Trash(journal: Journal(directory: url("Audit"))) { source in
            guard source.path.hasPrefix(prefix), source != denied else { throw CocoaError(.fileWriteNoPermission) }
            try FileManager.default.moveItem(at: source, to: staging.appendingPathComponent(source.lastPathComponent))
        }
    }

    private func install(_ id: String) throws {
        let plist = try PropertyListSerialization.data(
            fromPropertyList: ["CFBundleIdentifier": id, "CFBundlePackageType": "APPL"],
            format: .binary, options: 0)
        let file = try put("Home/Applications/Brush.app/Contents/Info.plist")
        try plist.write(to: file)
    }

    private func url(_ relative: String) -> URL { root.appendingPathComponent(relative) }

    /// Truncating a new file gives it the requested logical size without
    /// writing hundreds of MB of data for the large-file threshold tests.
    @discardableResult
    private func put(_ path: String, age: Double = 60, bytes: UInt64 = 10) throws -> URL {
        let file = url(path)
        try files.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data().write(to: file, options: .withoutOverwriting)
        let handle = try FileHandle(forWritingTo: file)
        defer { try? handle.close() }
        try handle.truncate(atOffset: bytes)
        try files.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -age * 86_400)], ofItemAtPath: file.path)
        return file
    }
}
