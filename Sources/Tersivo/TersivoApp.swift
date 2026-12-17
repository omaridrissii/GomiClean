import SwiftUI
import TersivoCore

@main
struct TersivoApp: App {
    @NSApplicationDelegateAdaptor(Lifecycle.self) private var lifecycle
    var body: some Scene {
        Window("Tersivo", id: "main") {
            Workspace()
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentMinSize)
        .defaultSize(width: 1050, height: 730)
        .commands { CommandGroup(replacing: .newItem) {} }
    }
}

final class Lifecycle: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

enum Page: String, CaseIterable, Identifiable {
    case overview = "Panoramica", clean = "Pulizia", apps = "Applicazioni"
    case large = "File grandi", history = "Registro", access = "Permessi"

    var id: Self { self }

    var symbol: String {
        switch self {
        case .overview: "square.grid.2x2"
        case .clean: "sparkles"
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
    var clean: Review?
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
    var filter: Kind?
    private var worker: Task<Void, Never>?
    private var jobID: UUID?

    var current: Review? {
        switch page {
        case .clean: clean
        case .large: large
        case .apps: removal
        default: nil
        }
    }

    func resetSelection() {
        search = ""
        filter = nil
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
            run("Lettura del registro…", work: { try Journal().recent() }) { self.entries = $0 }
        }
    }

    private func run<T: Sendable>(_ title: String, work: @escaping @Sendable () throws -> T,
                                  completion: @escaping (T) -> Void) {
        guard job == nil else { return }
        job = title
        processed = 0
        let id = UUID()
        jobID = id
        let operation = Task.detached(priority: .utility, operation: work)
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
                return
            } catch {
                notice = Notice(title: "Operazione interrotta", message: error.localizedDescription)
            }
        }
    }

    func cancel() {
        guard !writing else { return }
        worker?.cancel()
    }

    private func counter() -> @Sendable (Int) -> Void {
        { [weak self] value in
            Task { @MainActor in
                guard let self, self.jobID != nil else { return }
                self.processed = value
            }
        }
    }

    func scan() {
        show(.clean)
        clean = nil
        let report = counter()
        run("Analisi di cache e log…", work: { try TersivoCore.Scanner().cleanup(progress: report) }) {
            self.clean = $0
        }
    }

    func chooseFolder() {
        let picker = NSOpenPanel()
        picker.canChooseDirectories = true
        picker.canChooseFiles = false
        picker.allowsMultipleSelection = false
        picker.canCreateDirectories = false
        picker.directoryURL = folder ?? FileManager.default.homeDirectoryForCurrentUser
        picker.message = "Seleziona una sottocartella personale, esclusi Libreria e Applicazioni."
        picker.prompt = "Analizza"
        guard picker.runModal() == .OK, let url = picker.url else { return }
        findLarge(in: url)
    }

    func findLarge(in url: URL) {
        resetSelection()
        large = nil
        folder = url
        let threshold = Int64(minimumMB) * 1_000_000
        let report = counter()
        run("Ricerca dei file grandi…", work: {
            try TersivoCore.Scanner().large(in: url, minimumBytes: threshold, progress: report)
        }) { self.large = $0 }
    }

    func refreshApps() {
        apps = nil
        run("Elenco delle applicazioni…", work: { try AppCatalog().discover() }) { self.apps = $0 }
    }

    func analyze(_ app: InstalledApp) {
        run("Verifica di \(app.name)…", work: { try AppCatalog().preview(app) }) {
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
        clean = nil
        large = nil
        removal = nil
        apps = nil
        run("Verifica e spostamento nel Cestino…", work: {
            try Trash().execute(pending.review, selection: selection, confirmed: true)
        }) { result in
            let errors = result.errors.prefix(4).joined(separator: "\n")
            self.notice = Notice(
                title: "Nel Cestino \(result.moved) di \(result.requested)",
                message: errors.isEmpty
                    ? "Puoi ripristinare gli elementi dal Cestino. Lo spazio si libera quando lo svuoti dal Finder."
                    : "\(errors)\nConsulta il registro per i dettagli."
            )
        }
    }
}
