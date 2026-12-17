import AppKit
import Darwin
import Foundation

public enum ScanStage: Int, CaseIterable, Sendable {
    case caches, logs, temporary, large, orphans, performance
}

public struct ScanProgress: Sendable {
    public let stage: ScanStage
    public let visited: Int
    public let bytes: Int64

    public init(stage: ScanStage, visited: Int, bytes: Int64) {
        self.stage = stage
        self.visited = visited
        self.bytes = bytes
    }
}

public struct SmartReport: Sendable {
    public let review: Review
    public let metrics: SystemMetrics
    public let suggested: Set<URL>

    public init(review: Review, metrics: SystemMetrics, suggested: Set<URL>) {
        self.review = review
        self.metrics = metrics
        self.suggested = suggested
    }
}

/// A scan reads metadata sequentially. There is no timer, artificial progress
/// or wait for the interface to finish animating a previous stage.
public struct SmartScan: Sendable {
    private let home: URL
    private let systemCaches: URL
    private let temporary: URL?
    private let orphans: OrphanPolicy
    private let metrics: @Sendable () async -> SystemMetrics

    public init() {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let sampler = MetricsSampler()
        self.init(home: home, systemCaches: URL(fileURLWithPath: "/Library/Caches"),
                  temporary: Self.userTemporaryFolder(), applications: URL(fileURLWithPath: "/Applications"),
                  activeIDs: Scanner.runningIDs,
                  registered: { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) != nil },
                  metrics: { await sampler.sample() })
    }

    init(home: URL, systemCaches: URL, temporary: URL?, applications: URL,
         activeIDs: @escaping @Sendable () -> Set<String> = { [] },
         registered: @escaping @Sendable (String) -> Bool = { _ in false },
         metrics: @escaping @Sendable () async -> SystemMetrics = { SystemMetrics(cpuPercent: 0) }) {
        self.home = home
        self.systemCaches = systemCaches
        self.temporary = temporary
        self.metrics = metrics
        let catalog = AppCatalog(home: home, applications: applications) { [] }
        orphans = OrphanPolicy(catalog: catalog, activeIDs: { Set(activeIDs().map { $0.lowercased() }) },
                               registered: registered)
    }

    public func run(progress: @Sendable (ScanProgress) -> Void = { _ in }) async throws -> SmartReport {
        try Task.checkCancellation()
        let scanner = Scanner(home: home, activeIDs: orphans.activeIDs)
        let library = home.appendingPathComponent("Library")
        var items: [Candidate] = []
        var issues: [String] = []
        var suggested = Set<URL>()
        var visited = 0
        var bytes: Int64 = 0
        let started = ContinuousClock.now
        _ = await metrics() // Baseline for CPU deltas while the scan is running.

        for stage in ScanStage.allCases {
            try Task.checkCancellation()
            progress(ScanProgress(stage: stage, visited: visited, bytes: bytes))
            var nextUpdate = ContinuousClock.now + .milliseconds(125)
            var sources: [(URL, Kind)] = []
            var threshold: Int64 = 1
            var accept: @Sendable (URL) -> Bool = { _ in true }
            do {
                switch stage {
                case .caches:
                    sources = [(library.appendingPathComponent("Caches"), .cache), (systemCaches, .systemCache)]
                case .logs:
                    sources = [(library.appendingPathComponent("Logs"), .log)]
                case .temporary:
                    guard let temporary else {
                        throw ReviewIssue("Cartella temporanea personale non verificabile.")
                    }
                    sources = [(temporary, .temporary)]
                case .large:
                    let downloads = try scanner.personalFolder(home.appendingPathComponent("Downloads"))
                    sources = [(downloads, .large)]
                    threshold = Suggestions.largeThreshold
                case .orphans:
                    // MetricsSampler discards long inactive intervals. Refresh
                    // the baseline before inventory work on a lengthy scan.
                    if ContinuousClock.now - started > .seconds(5) { _ = await metrics() }
                    accept = try orphans.currentFilter()
                    sources = [(library.appendingPathComponent("Preferences"), .orphan)]
                case .performance:
                    break
                }
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                issues.append(error.localizedDescription)
                continue
            }

            for (base, kind) in sources {
                let initialVisited = visited
                let review = try scanner.scan([(base, kind)], threshold: threshold, accepts: accept) { count, found in
                    visited = initialVisited + count
                    let now = ContinuousClock.now
                    if now >= nextUpdate {
                        progress(ScanProgress(stage: stage, visited: visited, bytes: bytes + found))
                        nextUpdate = now + .milliseconds(125)
                    }
                }
                issues.append(contentsOf: review.issues)
                items.append(contentsOf: review.items)
                bytes += review.bytes
                for candidate in review.items {
                    try Task.checkCancellation()
                    if Suggestions.include(candidate, under: base) { suggested.insert(candidate.id) }
                }
            }
        }

        let readings = await metrics()
        try Task.checkCancellation()
        let review = Review(items: items, issues: issues, activeIDs: orphans.activeIDs, orphans: orphans)
        return SmartReport(review: review, metrics: readings, suggested: suggested)
    }

    /// Ask Darwin for the user's private temporary directory. Never trust a
    /// TMPDIR override or scan a shared fallback such as /tmp.
    private static func userTemporaryFolder() -> URL? {
        var path = [CChar](repeating: 0, count: Int(PATH_MAX))
        let count = confstr(_CS_DARWIN_USER_TEMP_DIR, &path, path.count)
        guard count > 1, count <= path.count else { return nil }
        var value = String(decoding: path.prefix(count - 1).map { UInt8(bitPattern: $0) }, as: UTF8.self)
        if value.hasPrefix("/var/folders/") { value = "/private" + value }
        guard value.hasPrefix("/private/var/folders/"),
              value.hasSuffix("/T/") || value.hasSuffix("/T") else { return nil }
        return URL(fileURLWithPath: value, isDirectory: true)
    }
}
