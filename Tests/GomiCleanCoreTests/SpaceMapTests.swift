import Foundation
import Testing
@testable import GomiCleanCore

struct SpaceMapTests {
    @Test func foldersSumOnlyEligibleFilesAndCannotBeSubmitted() throws {
        let home = URL(fileURLWithPath: "/private/tmp/GomiMap-\(UUID().uuidString)")
        let root = home.appendingPathComponent("Projects")
        let folder = root.appendingPathComponent("Photos")
        let fm = FileManager.default
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: home) }
        for (path, count) in [("Photos/a", 5), ("Photos/b", 7), ("video", 8), (".hidden", 100)] {
            try Data(repeating: 1, count: count).write(to: root.appendingPathComponent(path))
        }
        try fm.createSymbolicLink(at: root.appendingPathComponent("link"), withDestinationURL: folder)
        let review = try Scanner(home: home).large(in: root, minimumBytes: 1)
        let map = SpaceMap(root: root, review: review)
        let top = map.children(at: [])
        #expect(top.map(\.bytes) == [12, 8])
        #expect(top.map(\.count) == [2, 1])
        #expect(top.map(\.isFolder) == [true, false])
        #expect(map.children(at: ["Photos"]).map(\.bytes) == [7, 5])
        #expect(map.children(at: ["Photos", ".."]).isEmpty)
        let trash = Trash(journal: Journal(directory: home.appendingPathComponent("Log"))) { _ in
            Issue.record("A folder was incorrectly submitted.")
        }
        let directory = try #require(top.first)
        #expect(throws: ReviewIssue.self) {
            try trash.execute(review, selection: [directory.id], confirmed: true)
        }
    }
}

extension SpaceMapTests {
    @Test func duplicateComparisonRejectsSameSizeDifferentDataAndChangedFiles() throws {
        let home = URL(fileURLWithPath: "/private/tmp/CopyMap-\(UUID().uuidString)")
        let folder = home.appendingPathComponent("Photos")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: home) }
        for (name, value) in [("A", "abc"), ("B", "abc"), ("C", "xyz"), ("D", "abc")] {
            try Data(value.utf8).write(to: folder.appendingPathComponent(name))
        }
        let review = try Scanner(home: home).large(in: folder, minimumBytes: 1)
        try Data("changed".utf8).write(to: folder.appendingPathComponent("D"))
        let result = try SpaceMap(root: folder, review: review).compareCopies()
        #expect(result.skipped == 1)
        #expect(result.groups.map { $0.map { $0.url.lastPathComponent }.sorted() } == [["A", "B"]])
    }
}
