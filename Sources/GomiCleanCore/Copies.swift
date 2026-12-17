import CryptoKit
import Darwin
import Foundation

extension SpaceMap {
    public struct Copies: Identifiable, Sendable {
        public let id = UUID()
        public let groups: [[Candidate]]
        public let skipped: Int
    }

    /// Explicit opt-in only. Size is a fast prefilter, never evidence of equality.
    public func compareCopies() throws -> Copies {
        let eligible = review.items.filter { $0.kind == .large && !$0.isFolder }
        let sizes = Dictionary(grouping: eligible, by: \.bytes)
        var matches: [SHA256.Digest: [Candidate]] = [:]
        var skipped = 0
        for item in eligible where sizes[item.bytes, default: []].count > 1 {
            try Task.checkCancellation()
            do {
                let key = try fingerprint(item)
                matches[key, default: []].append(item)
            } catch is CancellationError {
                throw CancellationError()
            } catch { skipped += 1 }
        }
        let groups = matches.values.filter { $0.count > 1 }.sorted { $0[0].bytes > $1[0].bytes }
        return Copies(groups: groups, skipped: skipped)
    }

    private func fingerprint(_ item: Candidate) throws -> SHA256.Digest {
        let fd = open(item.url.path, O_RDONLY | O_NOFOLLOW_ANY | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else { throw ReviewIssue("Could not open file.") }
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? file.close() }
        guard try Stamp(descriptor: fd) == item.stamp else { throw ReviewIssue("File changed.") }
        var remaining = item.bytes
        var hash = SHA256()
        while remaining > 0 {
            try Task.checkCancellation()
            guard let data = try file.read(upToCount: Int(min(remaining, 1_048_576))), !data.isEmpty else {
                throw ReviewIssue("Short read.")
            }
            hash.update(data: data)
            remaining -= Int64(data.count)
        }
        guard try Stamp(descriptor: fd) == item.stamp, try Stamp(item.url) == item.stamp else {
            throw ReviewIssue("File changed.")
        }
        return hash.finalize()
    }
}
