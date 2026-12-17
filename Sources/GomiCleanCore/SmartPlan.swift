import Foundation

/// Why an item is left for individual review instead of being suggested.
public enum ManualReason: Sendable, Equatable {
    case large, sharedCache, download, unknownPreference, multipleExtensions, unrecognizedType, sensitivePath
}

/// Immutable presentation groups plus the user's exact, editable selection.
/// Build the groups off the main actor. Single-row changes use indexed lookups.
public struct SmartPlan: Sendable {
    public struct Group: Identifiable, Sendable {
        public let id: Kind
        public let items: [Candidate]
        public let bytes: Int64
        public let suggestedCount: Int
    }

    public enum Scope: Sendable { case all, selected, manual }

    /// Include the selection version so a late search cannot approve a different set of files.
    public struct Filter: Equatable, Sendable {
        let query: String
        let scope: Scope
        let revision: UInt64
    }

    public struct Matches: Sendable {
        public let filter: Filter
        public let groups: [Group]
        public let hiddenSelectionCount: Int
        private let counts: [Kind: Int]

        fileprivate init(filter: Filter, groups: [Group], counts: [Kind: Int], selectedCount: Int) {
            self.filter = filter
            self.groups = groups
            self.counts = counts
            hiddenSelectionCount = selectedCount - counts.values.reduce(0, +)
        }

        public func count(in kind: Kind) -> Int { counts[kind, default: 0] }
    }

    public let report: SmartReport
    public let groups: [Group]
    public private(set) var selected: Set<URL> = []
    public private(set) var selectedBytes: Int64 = 0
    public private(set) var manualCount: Int = 0
    private var revision: UInt64 = 0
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

    public func manualReason(for item: Candidate) -> ManualReason? {
        report.suggested.contains(item.id) ? nil : Suggestions.manualReason(item)
    }

    public func filter(query: String, scope: Scope) -> Filter? {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty || scope != .all else { return nil }
        return Filter(query: trimmed, scope: scope, revision: revision)
    }

    /// Runs on the cooperative pool. No metadata is fetched during a search.
    public func matches(for filter: Filter) async throws -> Matches {
        try Task.checkCancellation()
        var matches: [Group] = []
        var counts: [Kind: Int] = [:]
        for group in groups {
            var items: [Candidate] = []
            var bytes: Int64 = 0
            var suggestions = 0
            for item in group.items {
                try Task.checkCancellation()
                let selected = selected.contains(item.id)
                if filter.scope == .selected && !selected { continue }
                let suggested = report.suggested.contains(item.id)
                if filter.scope == .manual && suggested { continue }
                if !filter.query.isEmpty && !item.url.path.localizedStandardContains(filter.query) { continue }
                items.append(item)
                bytes += item.bytes
                if selected { counts[group.id, default: 0] += 1 }
                if suggested { suggestions += 1 }
            }
            if !items.isEmpty {
                matches.append(Group(id: group.id, items: items, bytes: bytes, suggestedCount: suggestions))
            }
        }
        return Matches(filter: filter, groups: matches, counts: counts, selectedCount: selected.count)
    }

    public mutating func clear() {
        revision &+= 1
        selected = []
        selectedBytes = 0
        counts = [:]
        manualCount = 0
    }

    public mutating func restoreSuggestions() {
        revision &+= 1
        selected = report.suggested
        selectedBytes = suggestedBytes
        counts = Dictionary(uniqueKeysWithValues: groups.map { ($0.id, $0.suggestedCount) })
        manualCount = 0
    }

    public mutating func toggle(_ id: URL) {
        guard let item = byURL[id] else { return }
        revision &+= 1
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
