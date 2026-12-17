import Foundation

/// Immutable presentation groups plus the user's exact, editable selection.
/// Build the groups off the main actor. Single-row changes use indexed lookups.
public struct SmartPlan: Sendable {
    public struct Group: Identifiable, Sendable {
        public let id: Kind
        public let items: [Candidate]
        public let bytes: Int64
        public let suggestedCount: Int
    }

    public let report: SmartReport
    public let groups: [Group]
    public private(set) var selected: Set<URL> = []
    public private(set) var selectedBytes: Int64 = 0
    public private(set) var manualCount: Int = 0
    private var counts: [Kind: Int] = [:]
    private let byURL: [URL: Candidate]
    private let suggestedBytes: Int64

    public init(_ report: SmartReport) {
        self.report = report
        let buckets = Dictionary(grouping: report.review.items, by: \.kind)
        let order: [Kind] = [.cache, .log, .temporary, .systemCache, .large, .orphan]
        groups = order.map { kind in
            let items = buckets[kind] ?? []
            return Group(id: kind, items: items, bytes: items.reduce(0) { $0 + $1.bytes },
                         suggestedCount: items.lazy.filter { report.suggested.contains($0.id) }.count)
        }
        byURL = Dictionary(report.review.items.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        suggestedBytes = report.review.items.reduce(0) { $0 + (report.suggested.contains($1.id) ? $1.bytes : 0) }
        restoreSuggestions()
    }

    public func count(in kind: Kind) -> Int { counts[kind, default: 0] }

    public mutating func clear() {
        selected = []
        selectedBytes = 0
        counts = [:]
        manualCount = 0
    }

    public mutating func restoreSuggestions() {
        selected = report.suggested
        selectedBytes = suggestedBytes
        counts = Dictionary(uniqueKeysWithValues: groups.map { ($0.id, $0.suggestedCount) })
        manualCount = 0
    }

    public mutating func toggle(_ id: URL) {
        guard let item = byURL[id] else { return }
        let delta: Int
        if selected.remove(id) != nil {
            delta = -1
        } else {
            selected.insert(id)
            delta = 1
        }
        counts[item.kind, default: 0] += delta
        selectedBytes += Int64(delta) * item.bytes
        if !report.suggested.contains(id) { manualCount += delta }
    }

    /// The group control can clear a group or reapply its recommendations.
    /// Other files always require a separate, deliberate choice per item.
    public mutating func toggleGroup(_ kind: Kind) {
        guard let group = groups.first(where: { $0.id == kind }) else { return }
        let clearGroup = count(in: kind) > 0
        for item in group.items {
            if clearGroup ? selected.contains(item.id) : report.suggested.contains(item.id) {
                toggle(item.id)
            }
        }
    }
}
