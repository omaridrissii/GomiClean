import SwiftUI
import TersivoCore

struct FileBrowser: View {
    @Bindable var store: Store

    var body: some View {
        VStack(spacing: 17) {
            if store.page == .clean {
                HStack {
                    Text("Cache da almeno 7 giorni e log da almeno 30 giorni.").foregroundStyle(.secondary)
                    Spacer()
                    if store.clean != nil {
                        Button { store.scan() } label: { Label("Ripeti", systemImage: "arrow.clockwise") }
                    }
                }
            } else {
                HStack(spacing: 12) {
                    Picker("Da", selection: $store.minimumMB) {
                        ForEach([100, 250, 500, 1000, 5000], id: \.self) { value in
                            Text(sizeText(Int64(value) * 1_000_000)).tag(value)
                        }
                    }.frame(width: 132)
                        .onChange(of: store.minimumMB) {
                            if let folder = store.folder, store.large != nil { store.findLarge(in: folder) }
                        }
                    if let url = store.folder {
                        Text(shortPath(url)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                        Button { store.findLarge(in: url) } label: { Image(systemName: "arrow.clockwise") }
                            .help("Ripeti ricerca")
                    }
                    Spacer()
                    Button("Scegli cartella…") { store.chooseFolder() }.prominent()
                }
            }

            if let review = store.current {
                Results(store: store, review: review)
            } else if store.page == .clean {
                EmptyState(symbol: "sparkles", title: "Quanto spazio puoi liberare?",
                           detail: "La scansione esamina le cache e i log della tua Libreria.\nControlla i risultati prima di scegliere cosa spostare.") {
                    Button("Avvia scansione") { store.scan() }.prominent()
                }
            } else {
                EmptyState(symbol: "folder", title: "Cerca in una cartella",
                           detail: "Scegli una sottocartella della tua cartella Inizio, ad esempio Download.\nLibreria, Applicazioni e pacchetti sono esclusi.") { EmptyView() }
            }
        }
    }
}

struct Applications: View {
    @Bindable var store: Store
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let review = store.removal, let app = review.app {
                HStack(spacing: 13) {
                    Button { store.removal = nil; store.resetSelection() } label: {
                        Label("Indietro", systemImage: "chevron.left")
                    }
                    Text(app.name).font(.headline)
                    Text(app.bundleID).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                }
                Text("Seleziona l’app e, se vuoi, le cartelle correlate. Possono contenere progetti, impostazioni e altri dati personali. Verifica nel Finder.")
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Results(store: store, review: review)
            } else {
                HStack {
                    searchField("Cerca per nome o identificativo", text: $store.search)
                    Button { store.refreshApps() } label: { Label("Aggiorna", systemImage: "arrow.clockwise") }
                }
                Text("Se l’app offre un proprio programma di disinstallazione, usalo per rimuovere anche servizi ed estensioni.")
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                if let apps = store.apps {
                    let filtered = apps.filter {
                        store.search.isEmpty || $0.name.localizedCaseInsensitiveContains(store.search)
                            || $0.bundleID.localizedCaseInsensitiveContains(store.search)
                    }
                    if filtered.isEmpty {
                        EmptyState(symbol: "square.stack.3d.up", title: "Nessuna applicazione",
                                   detail: "Controlla la ricerca o aggiorna l’elenco.") { EmptyView() }
                    } else {
                        ScrollView {
                            LazyVStack(spacing: 0) {
                                ForEach(filtered) { app in
                                    HStack(spacing: 12) {
                                        Image(nsImage: NSWorkspace.shared.icon(forFile: app.url.path))
                                            .resizable().frame(width: 36, height: 36)
                                        VStack(alignment: .leading, spacing: 4) {
                                            HStack {
                                                Text(app.name).fontWeight(.semibold)
                                                Text(app.version).foregroundStyle(.secondary)
                                            }
                                            Text(app.blockedReason ?? shortPath(app.url))
                                                .font(.caption).foregroundStyle(.secondary)
                                        }.lineLimit(1).help(app.url.path + "\n" + app.bundleID)
                                        Spacer()
                                        if let reason = app.blockedReason {
                                            Image(systemName: "lock").foregroundStyle(.secondary).help(reason)
                                        } else {
                                            Button("Esamina") { store.analyze(app) }
                                        }
                                    }.padding(.horizontal, 16).frame(height: 62)
                                    Divider().padding(.leading, 64)
                                }
                            }
                        }.surface()
                    }
                } else {
                    EmptyState(symbol: "arrow.clockwise", title: "Aggiorna l’elenco",
                               detail: "Ripeti la ricerca per vedere le app attualmente installate.") {
                        Button("Mostra applicazioni") { store.refreshApps() }.prominent()
                    }
                }
            }
        }
    }
}

@MainActor func searchField(_ prompt: String, text: Binding<String>) -> some View {
    HStack {
        Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
        TextField(prompt, text: text).textFieldStyle(.plain)
        if !text.wrappedValue.isEmpty {
            Button { text.wrappedValue = "" } label: { Image(systemName: "xmark.circle.fill") }
                .buttonStyle(.plain).foregroundStyle(.secondary).help("Cancella ricerca")
        }
    }.padding(9).surface(9)
}

struct EmptyState<Actions: View>: View {
    let symbol: String
    let title: String
    let detail: String
    @ViewBuilder let actions: () -> Actions

    var body: some View {
        VStack(spacing: 14) {
            SymbolTile(name: symbol, tint: .iris, side: 65).padding(.bottom, 4)
            Text(title).font(.system(size: 21, weight: .semibold))
            Text(detail).foregroundStyle(.secondary).multilineTextAlignment(.center).lineSpacing(4)
                .padding(.bottom, 6)
            actions()
        }.frame(maxWidth: .infinity, maxHeight: .infinity).surface()
    }
}

struct Results: View {
    @Bindable var store: Store
    let review: Review
    @State private var issues = false

    private var filtered: [Candidate] {
        review.items.filter {
            (store.filter == nil || store.filter == $0.kind) &&
            (store.search.isEmpty || $0.url.path.localizedCaseInsensitiveContains(store.search))
        }
    }

    var body: some View {
        let visible = filtered
        let selected = review.items.filter { store.selection.contains($0.id) }
        VStack(spacing: 13) {
            if !review.issues.isEmpty {
                Button { issues = true } label: {
                    Label("Scansione parziale · Vedi avvisi", systemImage: "exclamationmark.triangle")
                }
                .sheet(isPresented: $issues) {
                    VStack(alignment: .leading, spacing: 16) {
                        Text("Scansione parziale").font(.title2.bold())
                        Text("Primi 20 avvisi. Se l’accesso è negato, controlla la sezione Permessi.")
                        List(review.issues.indices, id: \.self) { i in
                            Text(review.issues[i]).textSelection(.enabled).padding(.vertical, 4)
                        }
                        Button("Chiudi") { issues = false }.keyboardShortcut(.cancelAction)
                    }.padding(24).frame(width: 550, height: 380)
                }
            }
            if review.items.isEmpty {
                EmptyState(symbol: "checkmark", title: "Nessun file trovato",
                           detail: "Nelle posizioni esaminate nessun file rispetta i criteri.") { EmptyView() }
            } else {
                if review.app == nil {
                    HStack(spacing: 16) {
                        searchField("Filtra per nome o percorso", text: $store.search)
                        if store.page == .clean {
                            Picker("Tipo", selection: $store.filter) {
                                Text("Tutti").tag(Kind?.none)
                                Text("Cache").tag(Kind?.some(.cache))
                                Text("Log").tag(Kind?.some(.log))
                            }.labelsHidden().pickerStyle(.segmented).frame(width: 185)
                        }
                    }
                }
                HStack {
                    Text("\(visible.count) di \(review.items.count) elementi • \(sizeText(review.bytes)) totali")
                        .foregroundStyle(.secondary)
                    Spacer()
                    if store.page == .clean && !visible.isEmpty {
                        Button("Seleziona risultati") { store.selection.formUnion(visible.map(\.url)) }
                    }
                    Button("Deseleziona tutto") { store.selection = [] }.disabled(selected.isEmpty)
                }
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(visible) { item in
                            itemRow(item)
                            Divider().padding(.leading, 45)
                        }
                    }
                }.surface()
                HStack(spacing: 12) {
                    Text("\(selected.count) selezionati").foregroundStyle(.secondary)
                    Text(sizeText(selected.reduce(0) { $0 + $1.bytes })).font(.headline)
                    Spacer()
                    Button("Rivedi selezione…") { store.ask(review) }.prominent()
                        .disabled(selected.isEmpty || (review.app.map { !store.selection.contains($0.url) } ?? false))
                }
            }
        }
    }

    private func itemRow(_ item: Candidate) -> some View {
        HStack(spacing: 12) {
            Toggle(item.url.lastPathComponent, isOn: Binding(
                get: { store.selection.contains(item.id) },
                set: { on in
                    if on { store.selection.insert(item.id) }
                    else if item.kind == .application { store.selection = [] }
                    else { store.selection.remove(item.id) }
                }
            )).toggleStyle(.checkbox).labelsHidden()
                .disabled(review.app.map { $0.url != item.url && !store.selection.contains($0.url) } ?? false)
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    if item.isFolder { Image(systemName: "folder.fill").foregroundStyle(.blue) }
                    Text(item.url.lastPathComponent).fontWeight(.medium).truncationMode(.middle)
                    Text(item.kind.rawValue).font(.caption).foregroundStyle(item.kind == .data ? Color.orange : .secondary)
                        .fixedSize()
                }
                Text(shortPath(item.url)).font(.caption).foregroundStyle(.secondary).truncationMode(.middle)
            }.lineLimit(1).help(item.url.path)
            Spacer()
            Text(item.modified, format: .dateTime.day().month().year()).font(.caption).foregroundStyle(.secondary)
            Text(sizeText(item.bytes)).monospacedDigit().frame(minWidth: 75, alignment: .trailing)
            Button { NSWorkspace.shared.activateFileViewerSelecting([item.url]) } label: {
                Image(systemName: "magnifyingglass")
            }.buttonStyle(.plain).help("Mostra nel Finder")
        }.padding(.horizontal, 16).frame(height: 58)
    }
}

struct Confirmation: View {
    let store: Store
    let pending: Request
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label("Spostare nel Cestino?", systemImage: "trash").font(.title2.bold())
            Text("\(pending.items.count) elementi • \(sizeText(pending.total)) stimati")
            if pending.review.app != nil {
                Text("Le cartelle selezionate verranno spostate con tutto il contenuto, inclusi eventuali documenti e impostazioni.")
                    .foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            } else if pending.items.first?.kind == .large {
                Text("Controlla gli originali. Se la cartella è sincronizzata, la modifica può propagarsi ad altri dispositivi.")
            } else {
                Text("Chiudi le app interessate. La ricostruzione delle cache può richiedere nuovi download.")
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    ForEach(pending.items) { item in
                        Text(item.url.path).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                        Divider()
                    }
                }.padding(14)
            }.surface(10)
            Text("Tersivo non svuoterà il Cestino.").foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button("Annulla") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Sposta nel Cestino", role: .destructive) { store.confirm(pending) }.buttonStyle(.borderedProminent).tint(.red)
            }.controlSize(.large)
        }.padding(24).frame(width: 550, height: 440)
    }
}
