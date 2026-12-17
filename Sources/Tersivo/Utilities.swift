import SwiftUI
import TersivoCore

struct Permissions: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                section("folder", "Accesso alle cartelle",
                        "Scegli una cartella personale per la ricerca dei file grandi. Puoi modificare le autorizzazioni in Impostazioni di Sistema → Privacy e Sicurezza → File e cartelle.")
                section("lock.shield", "Accesso completo al disco",
                        "Facoltativo. Concede accesso anche a dati privati. Valutalo solo in caso di percorsi esclusi per permessi insufficienti. Aggiungi Tersivo.app, riaprila e ripeti la scansione.")
                HStack {
                    Button("File e cartelle") { open("Privacy_FilesAndFolders") }
                    Button("Accesso completo al disco") { open("Privacy_AllFiles") }
                }.controlSize(.large)
                Divider()
                section("hand.raised", "Controllo locale",
                        "Tersivo non richiede privilegi di amministratore. Se macOS impedisce lo spostamento, l’elemento resta al suo posto. Le operazioni confermate e i relativi percorsi restano nel registro locale.")
            }.padding(24).surface()
        }
    }

    private func section(_ symbol: String, _ title: String, _ body: String) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Label(title, systemImage: symbol).font(.headline)
            Text(body).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true).lineSpacing(4)
        }
    }

    private func open(_ anchor: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)") {
            NSWorkspace.shared.open(url)
        }
    }
}

struct History: View {
    let store: Store

    var body: some View {
        VStack(spacing: 18) {
            HStack {
                Text("Ultime 500 voci locali, dalla più recente.").foregroundStyle(.secondary)
                Spacer()
                Button("Mostra nel Finder") {
                    NSWorkspace.shared.activateFileViewerSelecting([Journal().file])
                }.disabled(store.entries.isEmpty)
            }
            if store.entries.isEmpty {
                EmptyState(symbol: "clock.arrow.circlepath", title: "Registro vuoto",
                           detail: "Qui trovi le conferme e gli esiti degli spostamenti nel Cestino.") { EmptyView() }
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        ForEach(store.entries) { entry in
                            HStack {
                                Text(entry.outcome).fontWeight(.semibold)
                                Spacer()
                                Text(entry.date.formatted(date: .abbreviated, time: .standard))
                                    .foregroundStyle(.secondary)
                            }
                            Text(entry.path).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                            if !entry.detail.isEmpty {
                                Text(entry.detail).foregroundStyle(.secondary).textSelection(.enabled)
                            }
                            Divider()
                        }
                    }.padding(18)
                }.surface()
            }
        }
    }
}
