import Foundation
import XCTest
@testable import GomiCleanCore

final class AppCatalogTests: XCTestCase {
    private let files = FileManager.default
    private let home = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
        .appendingPathComponent("GomiCleanCatalog-\(UUID().uuidString)")
    private let testID = "org.example.Sketchpad"
    private var applications: URL { home.appendingPathComponent("Global") }
    private var catalog: AppCatalog { AppCatalog(home: home, applications: applications) { [] } }

    override func setUpWithError() throws {
        try directory(applications)
    }

    override func tearDownWithError() throws {
        try files.removeItem(at: home)
    }

    func testScansOnlyTwoLevelsAndSkipsSymlinks() throws {
        let main = try bundle("Global/Sketchpad", id: testID)
        try bundle("Applications/Vendor/Helper", id: "org.example.Helper")
        try bundle("Global/Vendor/Nested/Private", id: "org.example.Private")
        try files.createSymbolicLink(at: applications.appendingPathComponent("Alias.app"), withDestinationURL: main)
        let found = try catalog.discover()
        XCTAssertEqual(found.map(\.name), ["Helper", "Sketchpad"])
        XCTAssertTrue(found.allSatisfy { $0.blockedReason == nil })
        XCTAssertEqual(found.last?.version, "1.0")
    }

    func testProtectedAndUntrustedIdentifiersAreNeverEligible() throws {
        let ids = [
            "CoM.Apple.Calendar", "io.github.omaridrissii.GomiClean", "io.github.omaridrissii.Tersivo", "org.example/../../../Documents",
            "", "..", "org..example", "org.example.", "org.*", "org.example%2Fetc", "org.ex\u{0}tra"
        ]
        for (index, id) in ids.enumerated() {
            try bundle("Global/App\(index)", id: id)
        }
        let found = try catalog.discover()
        XCTAssertEqual(found.count, ids.count)
        for app in found {
            XCTAssertNotNil(app.blockedReason)
            XCTAssertThrowsError(try catalog.related(to: app))
        }
    }

    func testRevalidationDetectsOtherCopiesAndRunningHelpers() throws {
        let url = try bundle("Global/Sketchpad", id: testID)
        let original = try XCTUnwrap(catalog.discover().first)
        try catalog.validate(original)
        let active = AppCatalog(home: home, applications: applications) {
            [("org.example.Other", url.appendingPathComponent("Contents/Helpers/Tool.app"))]
        }
        XCTAssertThrowsError(try active.validate(original))
        let byID = AppCatalog(home: home, applications: applications) {
            [("org.example.SKETCHPAD", nil)]
        }
        XCTAssertThrowsError(try byID.validate(original))
        try bundle("Applications/Copy", id: testID.lowercased())
        XCTAssertThrowsError(try catalog.validate(original))
        XCTAssertTrue(try catalog.discover().allSatisfy { $0.blockedReason != nil })
    }

    func testPlistChangeAndSymlinkAreRejected() throws {
        try bundle("Global/Sketchpad", id: testID)
        let original = try XCTUnwrap(catalog.discover().first)
        try bundle("Global/Sketchpad", id: "org.example.Changed")
        XCTAssertThrowsError(try catalog.validate(original))
        let info = original.url.appendingPathComponent("Contents/Info.plist")
        let moved = home.appendingPathComponent("Info.plist")
        try files.moveItem(at: info, to: moved)
        try files.createSymbolicLink(at: info, withDestinationURL: moved)
        XCTAssertNotNil(try catalog.discover().first?.blockedReason)
    }

    func testOnlyExactScopedResiduesAreSuggested() throws {
        try bundle("Global/Sketchpad", id: testID)
        let app = try XCTUnwrap(catalog.discover().first)
        let library = home.appendingPathComponent("Library")
        let dirs = [
            "Caches/\(testID)", "Logs/\(testID)", "Saved Application State/\(testID).savedState",
            "Application Support/\(testID)"
        ]
        let decoys = [
            "Caches/\(testID).Helper", "Logs/Sketchpad", "Application Support/org.example",
            "Group Containers/\(testID)", "Containers/\(testID)", "Preferences"
        ]
        for path in dirs + decoys { try directory(library.appendingPathComponent(path)) }
        let preference = "Preferences/\(testID).plist"
        try Data([1]).write(to: library.appendingPathComponent(preference))
        let matches = try catalog.related(to: app).map(\.path)
        XCTAssertEqual(Set(matches), Set((dirs + [preference]).map { library.appendingPathComponent($0).path }))
    }

    func testRelatedRejectsSymlinkedParentsAndHardLinkedPreferences() throws {
        try bundle("Global/Sketchpad", id: testID)
        let app = try XCTUnwrap(catalog.discover().first)
        let library = home.appendingPathComponent("Library")
        try directory(library.appendingPathComponent("Preferences"))
        try directory(library.appendingPathComponent("Logs"))
        try directory(library.appendingPathComponent("Application Support/\(testID.lowercased())"))
        try directory(home.appendingPathComponent(testID))
        try files.createSymbolicLink(at: library.appendingPathComponent("Caches"), withDestinationURL: home)
        try files.createSymbolicLink(at: library.appendingPathComponent("Logs/\(testID)"), withDestinationURL: home)
        let shared = home.appendingPathComponent("Shared")
        try Data([1]).write(to: shared)
        try files.linkItem(at: shared, to: library.appendingPathComponent("Preferences/\(testID).plist"))
        XCTAssertTrue(try catalog.related(to: app).isEmpty)
    }

    private func directory(_ url: URL) throws {
        try files.createDirectory(at: url, withIntermediateDirectories: true)
    }

    @discardableResult
    private func bundle(_ path: String, id: String) throws -> URL {
        let bundle = home.appendingPathComponent(path + ".app")
        try directory(bundle.appendingPathComponent("Contents"))
        let plist = try PropertyListSerialization.data(
            fromPropertyList: [
                "CFBundlePackageType": "APPL",
                "CFBundleIdentifier": id,
                "CFBundleShortVersionString": "1.0"
            ],
            format: .binary, options: 0
        )
        try plist.write(to: bundle.appendingPathComponent("Contents/Info.plist"))
        return bundle
    }
}
