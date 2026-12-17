import Foundation
import XCTest
@testable import GomiCleanCore

/// All paths live inside a fresh fixture. The injected mover can only move
/// children of this fixture's fake home to another directory in the fixture.
final class ReviewTests: XCTestCase {
    private let files = FileManager.default
    private let root = URL(fileURLWithPath: "/private/tmp/GomiClean-\(UUID().uuidString)")
    private let bundleID = "org.example.Brush"
    private var home: URL { root.appendingPathComponent("Home") }
    private var staging: URL { root.appendingPathComponent("Staging") }
    private var journal: Journal { Journal(directory: root.appendingPathComponent("Audit")) }
    private var catalog: AppCatalog {
        AppCatalog(home: home, applications: root.appendingPathComponent("Global")) { [] }
    }

    override func setUpWithError() throws {
        try files.createDirectory(at: root, withIntermediateDirectories: false)
        for folder in [home, staging, root.appendingPathComponent("Global")] {
            try files.createDirectory(at: folder, withIntermediateDirectories: false)
        }
    }

    override func tearDownWithError() throws {
        try files.removeItem(at: root)
    }

    func testCleanupFiltersAgeTypeActiveAppsAndLinks() throws {
        try put("Library/Caches/Archived/old.bin", age: 8, bytes: 15)
        try put("Library/Logs/old.log", age: 31, bytes: 7)
        try put("Library/Logs/compressed.LOG.GZ", age: 31, bytes: 4)
        try put("Library/Caches/recent", age: 6)
        try put("Library/Logs/recent.log", age: 29)
        try put("Library/Logs/unrelated.txt")
        try put("Library/Logs/com.Apple.Test/debug.log")
        try put("Library/Caches/org.example.Active/old")
        try put("Library/Logs/org.example.Active/session.log")
        for suffix in [".db", ".SQLITE", ".sqlite3", "-wal", "-shm", "-journal", ".lock", ".plist", ".partial"] {
            try put("Library/Caches/state" + suffix)
        }
        let linked = try put("Library/Caches/linked")
        try files.linkItem(at: linked, to: url("Library/Caches/second"))
        try files.createSymbolicLink(at: url("Library/Caches/link"), withDestinationURL: linked)

        let review = try Scanner(home: home) { ["org.example.active"] }.cleanup()
        XCTAssertTrue(review.issues.isEmpty, review.issues.joined())
        XCTAssertEqual(review.items.map { $0.url.lastPathComponent }, ["old.bin", "old.log", "compressed.LOG.GZ"])
        XCTAssertEqual(review.items.map(\.kind), [.cache, .log, .log])
        XCTAssertEqual(review.bytes, 26)
    }

    func testLargeFilesRequireVisiblePersonalSubfolderAndMinimumSize() throws {
        let eligible = try put("Videos/clip.mov", bytes: 100)
        try put("Videos/small.mov", bytes: 99)
        try put("Videos/.private/secret.mov", bytes: 120)
        try put("Videos/Studio.app/Contents/asset.mov", bytes: 130)
        try put("Library/Archive/file.mov", bytes: 110)
        try put("Applications/file.mov", bytes: 110)
        try files.createSymbolicLink(at: url("Shortcut"), withDestinationURL: url("Videos"))

        let scanner = Scanner(home: home)
        let result = try scanner.large(in: url("Videos"), minimumBytes: 100)
        XCTAssertEqual(result.items.map(\.url.path), [eligible.path])
        XCTAssertEqual(result.items.first?.kind, .large)
        for denied in [root, home, staging, url("Library/Archive"), url("Applications"),
                       url("Videos/.private"), url("Videos/Studio.app/Contents"), url("Shortcut"), eligible] {
            XCTAssertThrowsError(try scanner.large(in: denied, minimumBytes: 1), denied.path)
        }
        XCTAssertThrowsError(try scanner.large(in: url("Videos"), minimumBytes: 0))
    }

    func testSymlinkedAncestorIsRejectedDuringScanAndRecheck() throws {
        let original = try put("Library/Caches/old.bin")
        try put("Library/Logs/new.log", age: 1)
        let scanner = Scanner(home: home)
        let review = try scanner.cleanup()
        XCTAssertEqual(review.items.count, 1)
        let library = url("Library")
        let relocated = root.appendingPathComponent("Relocated")
        try files.moveItem(at: library, to: relocated)
        try files.createSymbolicLink(at: library, withDestinationURL: relocated)

        let rescanned = try scanner.cleanup()
        XCTAssertTrue(rescanned.items.isEmpty)
        XCTAssertFalse(rescanned.issues.isEmpty)
        let receipt = try execute(review)
        XCTAssertEqual(receipt.moved, 0)
        XCTAssertFalse(receipt.errors.isEmpty)
        XCTAssertTrue(files.fileExists(atPath: original.path))
    }

    func testSameNameReplacementIsNotMovedAndOtherFilesSucceed() throws {
        let replaced = try put("Videos/first")
        let intact = try put("Videos/second")
        let review = try Scanner(home: home).large(in: url("Videos"), minimumBytes: 1)
        try files.moveItem(at: replaced, to: root.appendingPathComponent("Original"))
        try put("Videos/first")
        let receipt = try execute(review)
        XCTAssertEqual(receipt.requested, 2)
        XCTAssertEqual(receipt.moved, 1)
        XCTAssertEqual(receipt.errors.count, 1)
        XCTAssertTrue(files.fileExists(atPath: replaced.path))
        XCTAssertFalse(files.fileExists(atPath: intact.path))
        XCTAssertEqual(try journal.recent().first { $0.path == replaced.path }?.outcome, "Not moved")
    }

    func testConfirmationAndExactSelectionAreRequiredBeforeWritingJournal() throws {
        let file = try put("Videos/entry")
        try put("Videos/unselected")
        let review = try Scanner(home: home).large(in: url("Videos"), minimumBytes: 1)
        let selected = try XCTUnwrap(review.items.first { $0.url.path == file.path })
        let trash = mover()
        XCTAssertThrowsError(try trash.execute(review, selection: [], confirmed: true))
        XCTAssertThrowsError(try trash.execute(review, selection: [selected.id], confirmed: false))
        XCTAssertThrowsError(try trash.execute(review, selection: [selected.id, home], confirmed: true))
        XCTAssertTrue(try journal.recent().isEmpty)
        XCTAssertTrue(files.fileExists(atPath: file.path))

        let receipt = try trash.execute(review, selection: [selected.id], confirmed: true)
        XCTAssertEqual(receipt.moved, 1)
        XCTAssertTrue(receipt.errors.isEmpty)
        XCTAssertTrue(files.fileExists(atPath: url("Videos/unselected").path))
        let log = try journal.recent()
        XCTAssertEqual(log.map(\.outcome), ["Moved to Trash", "Confirmed"])
        XCTAssertEqual(log.map(\.path), [file.path, file.path])
        let attrs = try files.attributesOfItem(atPath: journal.file.path)
        XCTAssertEqual(attrs[.posixPermissions] as? Int, 0o600)
    }

    func testAppLaunchedAfterScanKeepsCache() throws {
        let file = try put("Library/Caches/org.example.Active/old")
        let signal = root.appendingPathComponent("Running")
        let scanner = Scanner(home: home) {
            FileManager.default.fileExists(atPath: signal.path) ? ["org.example.active"] : []
        }
        let review = try scanner.cleanup()
        XCTAssertEqual(review.items.count, 1)
        try Data().write(to: signal)
        let receipt = try execute(review)
        XCTAssertEqual(receipt.moved, 0)
        XCTAssertTrue(files.fileExists(atPath: file.path))
    }

    func testUnsafeJournalBlocksEveryMove() throws {
        let file = try put("Videos/entry")
        let review = try Scanner(home: home).large(in: url("Videos"), minimumBytes: 1)
        try files.createSymbolicLink(at: journal.file.deletingLastPathComponent(), withDestinationURL: staging)
        let receipt = try execute(review)
        XCTAssertEqual(receipt.moved, 0)
        XCTAssertFalse(receipt.errors.isEmpty)
        XCTAssertTrue(files.fileExists(atPath: file.path))
        XCTAssertTrue(try files.contentsOfDirectory(atPath: staging.path).isEmpty)
    }

    func testAppRequiredAndDataRemainsUnlessSelected() throws {
        let review = try appReview()
        XCTAssertEqual(review.items.map(\.kind), [.application, .residue, .data])
        let app = try XCTUnwrap(review.app)
        let residue = try XCTUnwrap(review.items.first { $0.kind == .residue })
        let data = try XCTUnwrap(review.items.first { $0.kind == .data })
        let trash = mover()
        XCTAssertThrowsError(try trash.execute(review, selection: [residue.id], confirmed: true))
        XCTAssertTrue(try journal.recent().isEmpty)

        let receipt = try trash.execute(review, selection: [app.url, residue.id], confirmed: true)
        XCTAssertEqual(receipt.moved, 2, receipt.errors.joined())
        XCTAssertFalse(files.fileExists(atPath: app.url.path))
        XCTAssertFalse(files.fileExists(atPath: residue.url.path))
        XCTAssertTrue(files.fileExists(atPath: data.url.path))
    }

    func testFailedAppMoveStopsBeforeRelatedData() throws {
        let review = try appReview()
        let app = try XCTUnwrap(review.app)
        let failing = Trash(journal: journal) { candidate in
            XCTAssertEqual(candidate, app.url)
            throw CocoaError(.fileWriteNoPermission)
        }
        let receipt = try failing.execute(review, selection: Set(review.items.map(\.id)), confirmed: true)
        XCTAssertEqual(receipt.moved, 0)
        XCTAssertEqual(receipt.errors.count, 1)
        XCTAssertTrue(review.items.allSatisfy { files.fileExists(atPath: $0.url.path) })
        XCTAssertEqual(try journal.recent().map(\.path), [app.url.path, app.url.path])
    }

    func testChangedHiddenDescendantInvalidatesWholeApp() throws {
        let review = try appReview()
        try put("Applications/Brush.app/Contents/Resources/.hidden", bytes: 180)
        let receipt = try execute(review)
        XCTAssertEqual(receipt.moved, 0)
        XCTAssertFalse(receipt.errors.isEmpty)
        XCTAssertTrue(review.items.allSatisfy { files.fileExists(atPath: $0.url.path) })
    }

    func testDuplicateInstalledAfterPreviewBlocksAndLogsAttempt() throws {
        let review = try appReview()
        let app = try XCTUnwrap(review.app)
        try files.copyItem(at: app.url, to: url("Applications/Copy.app"))
        XCTAssertThrowsError(try execute(review))
        XCTAssertEqual(try journal.recent().map(\.outcome), ["Blocked"])
        XCTAssertTrue(review.items.allSatisfy { files.fileExists(atPath: $0.url.path) })
    }

    private func appReview() throws -> Review {
        try put("Applications/Brush.app/Contents/Resources/.hidden")
        let data = try PropertyListSerialization.data(
            fromPropertyList: ["CFBundleIdentifier": bundleID, "CFBundlePackageType": "APPL"],
            format: .binary, options: 0
        )
        try data.write(to: url("Applications/Brush.app/Contents/Info.plist"))
        try put("Library/Caches/\(bundleID)/entry")
        try put("Library/Application Support/\(bundleID)/important.db")
        let app = try XCTUnwrap(catalog.discover().first)
        return try catalog.preview(app)
    }

    private func mover() -> Trash {
        let prefix = home.path + "/"
        let target = staging
        return Trash(journal: journal) { source in
            guard source.path.hasPrefix(prefix) else { throw CocoaError(.fileWriteNoPermission) }
            try FileManager.default.moveItem(at: source, to: target.appendingPathComponent(source.lastPathComponent))
        }
    }

    private func execute(_ review: Review) throws -> Receipt {
        try mover().execute(review, selection: Set(review.items.map(\.id)), confirmed: true)
    }

    private func url(_ path: String) -> URL { home.appendingPathComponent(path) }

    @discardableResult
    private func put(_ path: String, age: Double = 60, bytes: Int = 10) throws -> URL {
        let file = url(path)
        try files.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(repeating: 1, count: bytes).write(to: file)
        try files.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -age * 86_400)], ofItemAtPath: file.path)
        return file
    }
}
