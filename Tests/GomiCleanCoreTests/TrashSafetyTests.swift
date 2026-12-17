import Foundation
import Testing
import os
@testable import GomiCleanCore

/// Swift Testing creates a new suite for each case. All movers work inside
/// that case's temporary folder, including those simulating partial failures.
final class TrashSafetyTests: Sendable {
    private let root: URL
    private var files: FileManager { .default }
    private var journal: Journal { Journal(directory: url("Audit")) }
    private var scanner: GomiCleanCore.Scanner { GomiCleanCore.Scanner(home: root) }

    init() throws {
        let folder = URL(fileURLWithPath: "/private/tmp/GomiClean-Safety-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false,
                                                attributes: [.posixPermissions: 0o700])
        root = folder
        try files.createDirectory(at: url("Staging"), withIntermediateDirectories: false)
    }

    deinit { try? files.removeItem(at: root) }

    @Test func replacingAnAncestorWithoutChangingTheLeafBlocksTheMove() throws {
        let leaf = try put("Videos/Album/Concert/song.mov")
        let review = try preview()
        let before = try Stamp(leaf)
        try files.moveItem(at: url("Videos/Album"), to: url("Relocated"))
        try files.createDirectory(at: url("Videos/Album"), withIntermediateDirectories: false)
        try files.moveItem(at: url("Relocated/Concert"), to: url("Videos/Album/Concert"))
        try #require(try Stamp(leaf) == before)
        let result = try run(review)
        #expect(result.moved == 0)
        #expect(result.movedBytes == 0)
        #expect(!result.errors.isEmpty)
        #expect(files.fileExists(atPath: leaf.path))
    }

    @Test func replacingAFileAtTheStartOfExecutionIsDetected() throws {
        let leaf = try put("Videos/clip.mov")
        let review = try preview()
        let result = try mover().execute(review, selection: [leaf], confirmed: true) { count, _ in
            if count == 0 && !self.files.fileExists(atPath: self.url("Previous").path) {
                do {
                    try self.files.moveItem(at: leaf, to: self.url("Previous"))
                    try self.put("Videos/clip.mov")
                } catch { Issue.record(error) }
            }
        }
        #expect(result.moved == 0)
        #expect(!result.errors.isEmpty)
        #expect(files.fileExists(atPath: leaf.path))
    }

    @Test func changedSubfolderInvalidatesTheWholeDirectory() throws {
        try put("Videos/Album/Resources/Pack/asset")
        let folder = url("Videos/Album")
        let stamp = try Stamp(folder)
        let item = Candidate(folder, .data, stamp, tree: try Tree.inspect(folder, stamp: stamp))
        let review = Review(items: [item])
        try files.moveItem(at: url("Videos/Album/Resources/Pack"), to: url("Retired"))
        try put("Videos/Album/Resources/Pack/asset")
        try #require(try Stamp(folder) == stamp)
        let result = try run(review)
        #expect(result.moved == 0)
        #expect(!result.errors.isEmpty)
        #expect(files.fileExists(atPath: folder.path))
    }

    @Test func duplicatedRowsCannotMaskAnUnknownSelection() throws {
        let first = try put("Videos/clip.mov")
        let item = try #require(try preview().items.first)
        let review = Review(items: [item, item])
        let calls = OSAllocatedUnfairLock(initialState: 0)
        let trash = Trash(journal: journal) { _ in calls.withLock { $0 += 1 } }
        #expect(throws: ReviewIssue.self) {
            try trash.execute(review, selection: [first, url("Videos/unknown")], confirmed: true)
        }
        #expect(calls.withLock { $0 } == 0)
        #expect(try journal.recent().isEmpty)
    }

    @Test func confirmationIsSingleUseEvenDuringAReentrantCallback() throws {
        let file = try put("Videos/clip.mov")
        let review = try preview()
        let copy = review
        let calls = OSAllocatedUnfairLock(initialState: 0)
        let trash = Trash(journal: journal) { _ in calls.withLock { $0 += 1 } }
        let result = try trash.execute(review, selection: [file], confirmed: true) { processed, _ in
            if processed == 0 {
                #expect(throws: ReviewIssue.self) {
                    try trash.execute(copy, selection: [file], confirmed: true)
                }
            }
        }
        #expect(result.moved == 1)
        #expect(throws: ReviewIssue.self) {
            try trash.execute(copy, selection: [file], confirmed: true)
        }
        #expect(calls.withLock { $0 } == 1)
    }

    @Test func missingOrReplacedJournalStopsTheRemainingMoves() throws {
        let first = try put("Videos/first", size: 23)
        let second = try put("Videos/second", size: 11)
        let result = try run(preview(), afterMove: {
            try self.files.moveItem(at: self.journal.file, to: self.url("OriginalLog"))
            try Data().write(to: self.journal.file, options: .withoutOverwriting)
            try self.files.setAttributes([.posixPermissions: 0o600], ofItemAtPath: self.journal.file.path)
        })
        #expect(result.moved == 1)
        #expect(result.movedBytes == 23)
        #expect(result.requested == 2)
        #expect(!result.errors.isEmpty)
        #expect(!files.fileExists(atPath: first.path))
        #expect(files.fileExists(atPath: second.path))
        #expect(try Data(contentsOf: journal.file).isEmpty)
    }

    @Test func unrecordedFinalOutcomeStillReportsAnError() throws {
        try put("Videos/first", size: 23)
        let result = try run(preview(), afterMove: {
            try self.files.setAttributes([.posixPermissions: 0o644], ofItemAtPath: self.journal.file.path)
        })
        #expect(result.moved == result.requested)
        #expect(result.movedBytes == 23)
        #expect(!result.errors.isEmpty)
    }

    @Test func privateLogsOmitPathsAndErrorDetailsWithoutRewritingHistory() throws {
        let previous = try put("Videos/previous")
        _ = try run(preview())
        let file = try put("Videos/personal-record.mov")
        let audit = Journal(directory: url("Audit"), redactPaths: true)
        let trash = Trash(journal: audit) { source in
            throw ReviewIssue("Could not move \(source.path)")
        }
        let receipt = try trash.execute(preview(), selection: [file], confirmed: true)
        #expect(receipt.errors.first?.contains(file.path) == true)
        let entries = try audit.recent()
        try #require(entries.count == 4)
        #expect(entries[0].outcome == "Not moved")
        #expect(entries[0].path == entries[1].path)
        #expect(entries[0].path.hasPrefix("Private item "))
        #expect(entries[2].path == previous.path)
        #expect(entries[3].path == previous.path)
        let rawLog = try String(contentsOf: audit.file, encoding: .utf8)
        #expect(!rawLog.contains(file.lastPathComponent))
        #expect(!rawLog.contains("Could not move"))
    }

    @Test func movingSiblingsDoesNotInvalidateTheirParent() throws {
        try put("Videos/Subfolder/first", size: 15)
        try put("Videos/Subfolder/second", size: 18)
        let result = try run(preview())
        #expect(result.errors.isEmpty)
        #expect(result.moved == 2)
        #expect(result.movedBytes == 33)
    }

    private func preview() throws -> Review {
        try scanner.large(in: url("Videos"), minimumBytes: 1)
    }

    private func mover(afterMove: @escaping @Sendable () throws -> Void = {}) -> Trash {
        Trash(journal: journal) { source in
            guard source.path.hasPrefix(self.url("Videos").path + "/") else {
                throw CocoaError(.fileWriteNoPermission)
            }
            try self.files.moveItem(at: source, to: self.url("Staging").appendingPathComponent(source.lastPathComponent))
            try afterMove()
        }
    }

    private func run(_ review: Review, afterMove: @escaping @Sendable () throws -> Void = {}) throws -> Receipt {
        try mover(afterMove: afterMove).execute(review, selection: Set(review.items.map(\.url)), confirmed: true)
    }

    private func url(_ path: String) -> URL { root.appendingPathComponent(path) }

    @discardableResult
    private func put(_ path: String, size: Int = 10) throws -> URL {
        let file = url(path)
        try files.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(repeating: 1, count: size).write(to: file, options: .withoutOverwriting)
        return file
    }
}
