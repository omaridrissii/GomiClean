import SwiftUI
import GomiCleanCore

@main
struct GomiCleanApp: App {
    @NSApplicationDelegateAdaptor(Lifecycle.self) private var lifecycle
    var body: some Scene {
        Window("GomiClean", id: "main") {
            Workspace()
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentMinSize)
        .defaultSize(width: 1070, height: 744)
        .commands { CommandGroup(replacing: .newItem) {} }
    }
}

final class Lifecycle: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

enum Page: String, CaseIterable, Identifiable {
    case overview = "Smart Scan", apps = "Applications"
    case large = "Large Files", history = "Activity Log", access = "Permissions"

    var id: Self { self }

    var symbol: String {
        switch self {
        case .overview: "sparkles"
        case .apps: "square.stack.3d.up"
        case .large: "folder"
        case .history: "clock.arrow.circlepath"
        case .access: "lock.shield"
        }
    }
}

func sizeText(_ n: Int64?) -> String {
    guard let n else { return "—" }
    if n == 0 { return "0 B" }
    return n.formatted(.byteCount(style: .file, allowedUnits: .all, spellsOutZero: false))
}

func shortPath(_ url: URL) -> String {
    (url.path as NSString).abbreviatingWithTildeInPath
}

struct Request: Identifiable {
    let id = UUID()
    let review: Review
    let items: [Candidate]
    var total: Int64 { items.reduce(0) { $0 + $1.bytes } }
}

struct Notice: Identifiable {
    let id = UUID()
    let title: String
    let message: String
}

@MainActor @Observable
final class Store {
    var page: Page = .overview
    var metrics = SystemMetrics()
    enum Phase { case ready, scanning, summary, cleaning, finished }
    var phase: Phase = .ready
    var scanProgress = ScanProgress(stage: .caches, visited: 0, bytes: 0)
    var plan: SmartPlan?
    var movedBytes: Int64 = 0
    var requested = 0
    var receipt: Receipt?
    var large: Review?
    var removal: Review?
    var apps: [InstalledApp]?
    var entries: [LogEntry] = []
    var selection: Set<URL> = []
    var minimumMB = 500
    var folder: URL?
    var job: String?
    var processed = 0
    var writing = false
    var notice: Notice?
    var request: Request?
    var search = ""
    private var worker: Task<Void, Never>?
    private var jobID: UUID?

    func resetSelection() {
        search = ""
        selection = []
    }

    func show(_ destination: Page) {
        guard job == nil else { return }
        resetSelection()
        removal = nil
        page = destination
        if destination == .apps { refreshApps() }
        if destination == .history {
            entries = []
            run("Reading activity log…", work: { try Journal().recent() }) { self.entries = $0 }
        }
    }

    private func run<T: Sendable>(_ title: String, id: UUID = UUID(), priority: TaskPriority = .utility,
                                  work: @escaping @Sendable () async throws -> T,
                                  completion: @escaping (T) -> Void) {
        guard job == nil else { return }
        job = title
        processed = 0
        jobID = id
        let operation = Task.detached(priority: priority, operation: work)
        worker = Task {
            defer {
                job = nil
                worker = nil
                jobID = nil
                writing = false
            }
            do {
                let value = try await withTaskCancellationHandler {
                    try await operation.value
                } onCancel: { operation.cancel() }
                try Task.checkCancellation()
                completion(value)
            } catch is CancellationError {
                if phase == .scanning { phase = .ready }
                return
            } catch {
                if phase == .scanning || phase == .cleaning { resetScan() }
                notice = Notice(title: "Operation interrupted", message: error.localizedDescription)
            }
        }
    }

    func cancel() {
        guard !writing else { return }
        worker?.cancel()
    }

    func resetScan() {
        plan = nil
        receipt = nil
        phase = .ready
    }

    func scan(using engine: SmartScan = SmartScan()) {
        guard job == nil else { return }
        resetScan()
        scanProgress = ScanProgress(stage: .caches, visited: 0, bytes: 0)
        phase = .scanning
        let id = UUID()
        let update: @Sendable (ScanProgress) -> Void = { [weak self] progress in
            Task { @MainActor in
                guard let self, self.jobID == id,
                      self.scanProgress.stage.rawValue <= progress.stage.rawValue,
                      self.scanProgress.visited <= progress.visited else { return }
                self.scanProgress = progress
            }
        }
        run("Scanning", id: id, priority: .userInitiated, work: {
            let report = try await engine.run(progress: update)
            try Task.checkCancellation()
            return SmartPlan(report)
        }) {
            self.plan = $0
            self.phase = .summary
        }
    }

    /// Called only by the explicit confirmation in the visible summary.
    func cleanNow(using trash: Trash = Trash()) {
        guard job == nil, phase == .summary, let plan, !plan.selected.isEmpty else { return }
        let selection = plan.selected
        let review = plan.report.review
        let id = UUID()
        let update: @Sendable (Int, Int64) -> Void = { [weak self] count, bytes in
            Task { @MainActor in
                guard let self, self.jobID == id, count >= self.processed else { return }
                self.processed = count
                self.movedBytes = bytes
            }
        }
        writing = true
        phase = .cleaning
        movedBytes = 0
        requested = selection.count
        large = nil
        apps = nil
        run("Cleaning", id: id, work: {
            try trash.execute(review, selection: selection, confirmed: true, progress: update)
        }) { result in
            self.plan = nil
            self.receipt = result
            self.phase = .finished
        }
    }

    func chooseFolder() {
        let picker = NSOpenPanel()
        picker.canChooseDirectories = true
        picker.canChooseFiles = false
        picker.allowsMultipleSelection = false
        picker.canCreateDirectories = false
        picker.directoryURL = folder ?? FileManager.default.homeDirectoryForCurrentUser
        picker.message = "Choose a folder inside your home folder, excluding Library and Applications."
        picker.prompt = "Scan"
        guard picker.runModal() == .OK, let url = picker.url else { return }
        findLarge(in: url)
    }

    func findLarge(in url: URL) {
        resetSelection()
        large = nil
        folder = url
        let threshold = Int64(minimumMB) * 1_000_000
        let id = UUID()
        let report: @Sendable (Int) -> Void = { [weak self] value in
            Task { @MainActor in
                guard let self, self.jobID == id else { return }
                self.processed = value
            }
        }
        run("Looking for large files…", id: id, work: {
            try GomiCleanCore.Scanner().large(in: url, minimumBytes: threshold, progress: report)
        }) { self.large = $0 }
    }

    func refreshApps() {
        apps = nil
        run("Listing applications…", work: { try AppCatalog().discover() }) { self.apps = $0 }
    }

    func analyze(_ app: InstalledApp) {
        run("Checking \(app.name)…", work: { try AppCatalog().preview(app) }) {
            self.resetSelection()
            self.removal = $0
        }
    }

    func ask(_ review: Review) {
        let items = review.items.filter { selection.contains($0.id) }
        guard !items.isEmpty else { return }
        request = Request(review: review, items: items)
    }

    func confirm(_ pending: Request) {
        guard pending.id == request?.id, job == nil else { return }
        request = nil
        writing = true
        let selection = Set(pending.items.map(\.url))
        resetSelection()
        resetScan()
        large = nil
        removal = nil
        apps = nil
        run("Checking items and moving them to Trash…", work: {
            try Trash().execute(pending.review, selection: selection, confirmed: true)
        }) { result in
            let errors = result.errors.prefix(4).joined(separator: "\n")
            self.notice = Notice(
                title: "Moved \(result.moved) of \(result.requested) to Trash",
                message: errors.isEmpty
                    ? "You can restore items from the Trash. Space becomes available when you empty it in Finder."
                    : "\(errors)\nCheck the activity log for details."
            )
        }
    }
}
