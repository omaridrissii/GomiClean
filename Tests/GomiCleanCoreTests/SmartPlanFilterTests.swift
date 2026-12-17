import Foundation
import Testing
@testable import GomiCleanCore

final class SmartPlanFilterTests: Sendable {
    private let root: URL
    private let report: SmartReport

    init() throws {
        let home = URL(fileURLWithPath: "/private/tmp/GomiClean-Filters-\(UUID().uuidString)")
        root = home
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: false,
                                                attributes: [.posixPermissions: 0o700])
        var items: [Candidate] = []
        var suggested = Set<URL>()
        for (kind, path, size): (Kind, String, UInt64) in [
            (.cache, "Paint/Café.cache", 13), (.cache, "Paint/image.png", 14),
            (.cache, "Photo/large.cache", 500_000_000), (.log, "Paint/renderer.log.gz", 20),
            (.temporary, "Photo/export.zip.tmp", 24), (.temporary, "Photo/token.tmp", 27),
            (.large, "Downloads/clip.mov", 502_000_000), (.systemCache, "Shared/icon.cache", 80),
            (.orphan, "Preferences/org.example.Brush.plist", 100)
        ] {
            let url = home.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data().write(to: url, options: .withoutOverwriting)
            let file = try FileHandle(forWritingTo: url)
            try file.truncate(atOffset: size)
            try file.close()
            let item = Candidate(url, kind, try Stamp(url))
            items.append(item)
            if Suggestions.include(item, under: home) { suggested.insert(url) }
        }
        report = SmartReport(review: Review(items: items), metrics: SystemMetrics(), suggested: suggested)
    }

    deinit { try? FileManager.default.removeItem(at: root) }

    @Test func searchIsCaseAndAccentInsensitiveAndPreservesTotals() async throws {
        let plan = SmartPlan(report)
        #expect(plan.filter(query: "  \n", scope: .all) == nil)
        let query = try #require(plan.filter(query: "  CAFE  ", scope: .all))
        let found = try await plan.matches(for: query)
        #expect(found.groups.map(\.id) == [.cache])
        #expect(found.groups.first?.bytes == 13)
        #expect(found.count(in: .cache) == 1)
        #expect(found.hiddenSelectionCount == 1)
        let paths = try #require(plan.filter(query: "/paint/", scope: .all))
        let painted = try await plan.matches(for: paths)
        #expect(painted.groups.map(\.id) == [.cache, .log])
        #expect(painted.groups.first?.bytes == 27)
        #expect(painted.hiddenSelectionCount == 0)
        #expect(plan.selectedBytes == 33)
        #expect(plan.selected == report.suggested)
    }

    @Test func selectedScopeAndHiddenCountsFollowEditsEvenWhenCountIsUnchanged() async throws {
        var plan = SmartPlan(report)
        let old = try #require(plan.filter(query: "paint", scope: .selected))
        let original = try await plan.matches(for: old)
        #expect(original.hiddenSelectionCount == 0)
        #expect(original.groups.flatMap(\.items).count == 2)
        plan.toggle(root.appendingPathComponent("Paint/Café.cache"))
        plan.toggle(root.appendingPathComponent("Photo/token.tmp"))
        let updated = try #require(plan.filter(query: "paint", scope: .selected))
        #expect(updated != original.filter)
        let narrowed = try await plan.matches(for: updated)
        #expect(narrowed.hiddenSelectionCount == 1)
        #expect(narrowed.groups.map(\.id) == [.log])
        let allSelected = try #require(plan.filter(query: "", scope: .selected))
        let revealed = try await plan.matches(for: allSelected)
        #expect(revealed.hiddenSelectionCount == 0)
        #expect(Set(revealed.groups.flatMap(\.items).map(\.id)) == plan.selected)
        #expect(revealed.groups.reduce(0) { $0 + $1.bytes } == plan.selectedBytes)
        #expect(plan.manualCount == 1)
        plan.clear()
        let empty = try #require(plan.filter(query: "", scope: .selected))
        #expect(try await plan.matches(for: empty).groups.isEmpty)
    }

    @Test func manualFilterExplainsEveryExclusionWithoutSelectingIt() async throws {
        var plan = SmartPlan(report)
        let manual = try #require(plan.filter(query: "", scope: .manual))
        let results = try await plan.matches(for: manual)
        #expect(results.hiddenSelectionCount == 2)
        let rows = results.groups.flatMap(\.items)
        #expect(rows.count == 7)
        #expect(rows.map { plan.manualReason(for: $0) } == [
            .unrecognizedType, .large, .multipleExtensions, .sensitivePath,
            .sharedCache, .download, .unknownPreference
        ])
        for item in report.review.items where report.suggested.contains(item.id) {
            #expect(plan.manualReason(for: item) == nil)
        }
        plan.toggle(rows[0].id)
        #expect(plan.manualReason(for: rows[0]) == .unrecognizedType)
        let missing = try #require(plan.filter(query: "/no-such-folder/", scope: .manual))
        let none = try await plan.matches(for: missing)
        #expect(none.groups.isEmpty)
        #expect(none.hiddenSelectionCount == plan.selected.count)
        #expect(plan.manualCount == 1)
    }
}
