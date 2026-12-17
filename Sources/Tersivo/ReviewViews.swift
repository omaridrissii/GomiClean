import SwiftUI
import TersivoCore

struct FileBrowser: View {
    @Bindable var store: Store

    var body: some View {
        if let review = store.large, let folder = store.folder {
            VStack(spacing: 16) {
                HStack(spacing: 12) {
                    Image(systemName: "folder.fill").foregroundStyle(Color.lagoon)
                    Text(shortPath(folder)).font(.headline).lineLimit(1).truncationMode(.middle)
                        .help(folder.path)
                    Spacer(minLength: 0)
                    threshold
                    Button("Cambia cartella…") { store.chooseFolder() }
                    Button { store.findLarge(in: folder) } label: {
                        Label("Ripeti ricerca", systemImage: "arrow.clockwise")
                    }.labelStyle(.iconOnly).help("Ripeti ricerca")
                }
                Results(store: store, review: review)
            }
        } else {
            EmptyState(symbol: "folder.fill", title: "Trova i file più grandi",
                       detail: "Scegli una cartella personale, ad esempio Download.\nLa ricerca esclude Libreria, Applicazioni e pacchetti.") {
                HStack(spacing: 16) {
                    threshold
                    Button("Scegli cartella…") { store.chooseFolder() }.prominent()
                }.controlSize(.large)
            }
        }
    }

    private var threshold: some View {
        Picker("Da", selection: $store.minimumMB) {
            ForEach([100, 250, 500, 1000, 5000], id: \.self) { value in
                Text(sizeText(Int64(value) * 1_000_000)).tag(value)
            }
        }.frame(width: 136)
            .onChange(of: store.minimumMB) {
                if let folder = store.folder, store.large != nil { store.findLarge(in: folder) }
            }
    }
}

struct Applications: View {
    @Bindable var store: Store
    @State private var availableOnly = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let review = store.removal, let app = review.app {
                HStack(spacing: 12) {
                    Button {
                        store.removal = nil
                        store.resetSelection()
                    } label: {
                        Label("Indietro", systemImage: "chevron.left")
                    }.keyboardShortcut(.cancelAction)
                    Divider().frame(height: 22)
                    AppIcon(url: app.url)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(app.name).font(.title3.weight(.semibold))
                        Text(app.bundleID).foregroundStyle(.secondary)
                    }.lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Text(sizeText(review.bytes)).font(.title3.weight(.semibold)).monospacedDigit()
                        .help("Dimensione dell’app e dei file correlati")
                }
                Text("Seleziona prima l’app. Controlla nel Finder le cartelle correlate prima di includerle. Potrebbero contenere progetti e impostazioni.")
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true).lineSpacing(2)
                Results(store: store, review: review)
            } else if let apps = store.apps {
                catalog(apps)
            } else {
                EmptyState(symbol: "square.stack.3d.up", title: "Applicazioni installate",
                           detail: "Aggiorna l’elenco per esaminare le app e i file correlati.") {
                    Button("Mostra applicazioni") { store.refreshApps() }.prominent()
                }
            }
        }
    }

    private func catalog(_ apps: [InstalledApp]) -> some View {
        let matches = apps.filter {
            store.search.isEmpty || $0.name.localizedCaseInsensitiveContains(store.search)
                || $0.bundleID.localizedCaseInsensitiveContains(store.search)
        }
        let available = matches.filter { $0.blockedReason == nil }
        let visible = availableOnly ? available : matches
        return VStack(spacing: 16) {
            HStack(spacing: 12) {
                searchField("Nome o identificativo", text: $store.search)
                Picker("Applicazioni", selection: $availableOnly) {
                    Text("Tutte (\(matches.count))").tag(false)
                    Text("Esaminabili (\(available.count))").tag(true)
                }.labelsHidden().pickerStyle(.segmented).frame(width: 245)
                Button { store.refreshApps() } label: {
                    Label("Aggiorna", systemImage: "arrow.clockwise")
                }.labelStyle(.iconOnly).controlSize(.large).help("Aggiorna elenco")
            }
            if visible.isEmpty {
                EmptyState(symbol: "magnifyingglass", title: "Nessuna applicazione",
                           detail: "Modifica la ricerca o aggiorna l’elenco.") {
                    if !store.search.isEmpty || availableOnly {
                        Button("Mostra tutte") { store.search = ""; availableOnly = false }
                    }
                }
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(visible) { app in
                            HStack(spacing: 13) {
                                AppIcon(url: app.url)
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack {
                                        Text(app.name).font(.headline)
                                        if app.version != "—" {
                                            Text(app.version).font(.subheadline).foregroundStyle(.secondary)
                                        }
                                    }
                                    Text(app.blockedReason ?? shortPath(app.url))
                                        .font(.subheadline).foregroundStyle(.secondary)
                                }.lineLimit(1).truncationMode(.middle).help(app.url.path + "\n" + app.bundleID)
                                Spacer()
                                if let reason = app.blockedReason {
                                    Image(systemName: "lock").foregroundStyle(.secondary)
                                        .accessibilityLabel(reason).help(reason)
                                } else {
                                    Button("Esamina") { store.analyze(app) }
                                        .accessibilityLabel("Esamina \(app.name)")
                                }
                            }.padding(.horizontal, 18).frame(height: 65).modifier(RowHighlight())
                            if app.id != visible.last?.id { Divider().padding(.leading, 70) }
                        }
                    }
                }.clipShape(RoundedRectangle(cornerRadius: 16)).surface()
                Label("Se l’app offre un programma di disinstallazione, usalo per rimuovere anche servizi ed estensioni.",
                      systemImage: "info.circle")
                    .font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

private struct AppIcon: View {
    let url: URL
    @State private var icon: NSImage?

    var body: some View {
        Group {
            if let icon {
                Image(nsImage: icon).resizable()
            } else {
                Image(systemName: "app.dashed").foregroundStyle(.tertiary)
            }
        }.frame(width: 39, height: 39).accessibilityHidden(true)
            .task(id: url) { icon = NSWorkspace.shared.icon(forFile: url.path) }
    }
}

private struct RowHighlight: ViewModifier {
    var selected = false
    @State private var hovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.contentShape(Rectangle())
            .background(Color.iris.opacity(selected ? (hovering ? 0.13 : 0.09) : (hovering ? 0.05 : 0)))
            .onHover { hovering = $0 }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: hovering)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: selected)
    }
}

@MainActor func searchField(_ prompt: String, text: Binding<String>) -> some View {
    HStack(spacing: 8) {
        Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
        TextField(prompt, text: text).textFieldStyle(.plain)
        if !text.wrappedValue.isEmpty {
            Button { text.wrappedValue = "" } label: {
                Label("Cancella ricerca", systemImage: "xmark.circle.fill")
            }.labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(.secondary).help("Cancella ricerca")
        }
    }.padding(.horizontal, 12).frame(height: 36).surface(11)
}

struct EmptyState<Actions: View>: View {
    let symbol: String
    let title: String
    let detail: String
    @ViewBuilder let actions: () -> Actions

    var body: some View {
        VStack(spacing: 12) {
            SymbolTile(name: symbol, tint: .iris, side: 64).padding(.bottom, 7)
            Text(title).font(.system(size: 21, weight: .semibold))
            Text(detail).foregroundStyle(.secondary).multilineTextAlignment(.center).lineSpacing(4)
                .padding(.bottom, 10)
            actions()
        }.frame(maxWidth: .infinity, maxHeight: .infinity).surface()
    }
}

private struct Results: View {
    @Bindable var store: Store
    let review: Review
    @State private var issues = false

    var body: some View {
        VStack(spacing: 14) {
            if !review.issues.isEmpty {
                Button { issues = true } label: {
                    Label("Scansione parziale · Vedi avvisi", systemImage: "exclamationmark.triangle")
                }.sheet(isPresented: $issues) {
                    VStack(alignment: .leading, spacing: 16) {
                        Text("Scansione parziale").font(.title2.bold())
                        Text("Se l’accesso è negato, controlla la sezione Permessi.").foregroundStyle(.secondary)
                        List(review.issues.indices, id: \.self) { i in
                            Text(review.issues[i]).textSelection(.enabled).padding(.vertical, 4)
                        }
                        HStack {
                            Spacer()
                            Button("Chiudi") { issues = false }.keyboardShortcut(.cancelAction)
                        }
                    }.padding(24).frame(width: 550, height: 380)
                }
            }
            if review.items.isEmpty {
                EmptyState(symbol: "magnifyingglass", title: "Nessun file trovato",
                           detail: "Nelle posizioni esaminate nessun file rispetta i criteri.") { EmptyView() }
            } else {
                let visible = store.search.isEmpty ? review.items : review.items.filter {
                    $0.url.path.localizedCaseInsensitiveContains(store.search)
                }
                if review.app == nil {
                    HStack(spacing: 14) {
                        searchField("Filtra per nome o percorso", text: $store.search)
                        Text("\(visible.count) di \(review.items.count) file").foregroundStyle(.secondary)
                        Text(sizeText(review.bytes)).font(.headline).help("Totale dei file trovati")
                    }
                }
                if visible.isEmpty {
                    EmptyState(symbol: "magnifyingglass", title: "Nessun risultato",
                               detail: "Modifica il filtro per trovare altri file.") {
                        Button("Mostra tutti i file") { store.search = "" }
                    }
                } else {
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(visible) { item in
                                itemRow(item)
                                if item.id != visible.last?.id { Divider().padding(.leading, 48) }
                            }
                        }
                    }.clipShape(RoundedRectangle(cornerRadius: 16)).surface()
                }
                selectionBar
            }
        }
    }

    private var selectionBar: some View {
        let selection = store.selection
        let count = selection.count
        let bytes = review.items.reduce(Int64.zero) { selection.contains($1.id) ? $0 + $1.bytes : $0 }
        let hidden = store.search.isEmpty ? 0 : selection.filter {
            !$0.path.localizedCaseInsensitiveContains(store.search)
        }.count
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(sizeText(bytes)).monospacedDigit().font(.title3.weight(.semibold))
                HStack(spacing: 5) {
                    Text(count == 1 ? "1 selezionato" : "\(count) selezionati")
                    if hidden > 0 {
                        Text(hidden == 1 ? "· 1 nascosto dal filtro" : "· \(hidden) nascosti dal filtro")
                    }
                }.font(.subheadline).foregroundStyle(.secondary)
            }
            if count > 0 {
                Button("Deseleziona tutto") { store.selection = [] }.buttonStyle(.link)
            }
            Spacer()
            Button("Rivedi selezione…") { store.ask(review) }.prominent()
                .disabled(count == 0 || (review.app.map { !store.selection.contains($0.url) } ?? false))
        }
    }

    private func itemRow(_ item: Candidate) -> some View {
        let enabled = review.app.map { item.url == $0.url || store.selection.contains($0.url) } ?? true
        let checked = Binding<Bool>(
            get: { store.selection.contains(item.id) },
            set: { on in
                if on { store.selection.insert(item.id) }
                else if item.kind == .application { store.selection = [] }
                else { store.selection.remove(item.id) }
            }
        )
        return HStack(spacing: 12) {
            Toggle(isOn: checked) {
                HStack(spacing: 11) {
                    Image(systemName: item.isFolder ? "folder.fill" : "doc.fill")
                        .foregroundStyle(item.kind == .data ? Color.orange : .iris).font(.title3)
                        .frame(width: 23)
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(item.url.lastPathComponent).fontWeight(.medium).truncationMode(.middle)
                            if item.kind != .large {
                                Text(item.kind.rawValue).font(.caption).foregroundStyle(.secondary).fixedSize()
                            }
                        }
                        Text(shortPath(item.url)).font(.subheadline).foregroundStyle(.secondary).truncationMode(.middle)
                    }.lineLimit(1)
                }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }.toggleStyle(.checkbox).disabled(!enabled)
                .help(enabled ? item.url.path : "Seleziona prima l’app")
            Text(item.modified, format: .dateTime.day().month().year()).font(.subheadline)
                .foregroundStyle(.secondary).fixedSize()
            Text(sizeText(item.bytes)).monospacedDigit().fontWeight(.medium)
                .frame(minWidth: 75, alignment: .trailing).fixedSize()
            Button { NSWorkspace.shared.activateFileViewerSelecting([item.url]) } label: {
                Label("Mostra nel Finder", systemImage: "magnifyingglass")
            }.labelStyle(.iconOnly).buttonStyle(.borderless).help("Mostra nel Finder")
        }.padding(.horizontal, 18).frame(height: 64).modifier(RowHighlight(selected: checked.wrappedValue))
    }
}

struct Confirmation: View {
    let store: Store
    let pending: Request
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 14) {
                SymbolTile(name: "trash", tint: .red, side: 46)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Spostare nel Cestino?").font(.title2.bold())
                    let count = pending.items.count
                    Text("\(count == 1 ? "1 elemento" : "\(count) elementi") · \(sizeText(pending.total))")
                        .monospacedDigit().foregroundStyle(.secondary)
                }
            }
            Text(pending.review.app != nil
                 ? "Le cartelle selezionate verranno spostate con tutto il contenuto, inclusi eventuali documenti e impostazioni."
                 : "Se la cartella è sincronizzata, la modifica può propagarsi ad altri dispositivi. Controlla i file prima di confermare.")
                .fixedSize(horizontal: false, vertical: true).lineSpacing(2)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    ForEach(pending.items) { item in
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            Text(item.url.path).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                            Text(sizeText(item.bytes)).monospacedDigit().foregroundStyle(.secondary).fixedSize()
                        }
                        if item.id != pending.items.last?.id { Divider() }
                    }
                }.padding(16)
            }.clipShape(RoundedRectangle(cornerRadius: 12)).surface(12)
            Text("Tersivo non svuoterà il Cestino.").foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button("Annulla") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Sposta nel Cestino", role: .destructive) { store.confirm(pending) }
                    .buttonStyle(.borderedProminent).tint(.red)
            }.controlSize(.large)
        }.padding(24).frame(width: 550, height: 440)
    }
}
