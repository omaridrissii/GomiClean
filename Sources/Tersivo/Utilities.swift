import SwiftUI
import TersivoCore

struct Permissions: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                section("folder.fill", tint: .iris, title: "File e cartelle",
                        detail: "La scansione cerca file grandi in Download. Se macOS nega l’accesso, verifica i permessi di Tersivo in Privacy e Sicurezza.",
                        anchor: "Privacy_FilesAndFolders")
                section("lock.shield.fill", tint: .orchid, title: "Accesso completo al disco",
                        detail: "È facoltativo e include dati privati. Valutalo solo se alcuni percorsi restano inaccessibili. Dopo aver aggiunto Tersivo, riapri l’app e ripeti la scansione.",
                        anchor: "Privacy_AllFiles")
                section("hand.raised.fill", tint: .lagoon, title: "Dati locali",
                        detail: "Tersivo non richiede privilegi di amministratore. I percorsi e gli esiti delle operazioni confermate restano nel registro su questo Mac.")
            }.padding(.vertical, 1)
        }
    }

    private func section(_ symbol: String, tint: Color, title: String, detail: String,
                         anchor: String? = nil) -> some View {
        HStack(alignment: .top, spacing: 16) {
            SymbolTile(name: symbol, tint: tint, side: 42)
            VStack(alignment: .leading, spacing: 9) {
                Text(title).font(.system(size: 16, weight: .semibold))
                Text(detail).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true).lineSpacing(3)
                if let anchor {
                    Button {
                        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)") {
                            NSWorkspace.shared.open(url)
                        }
                    } label: {
                        Label("Apri Impostazioni di Sistema", systemImage: "arrow.up.forward.square")
                    }.accessibilityLabel("Apri \(title) nelle Impostazioni di Sistema")
                        .padding(.top, 4)
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
        }.padding(21).surface()
    }
}

struct History: View {
    let store: Store
    @State private var search = ""

    var body: some View {
        if store.entries.isEmpty {
            EmptyState(symbol: "clock.arrow.circlepath", title: "Registro vuoto",
                       detail: "Qui trovi le conferme e gli esiti degli spostamenti nel Cestino.") { EmptyView() }
        } else {
            let entries = store.entries.filter {
                search.isEmpty || $0.path.localizedCaseInsensitiveContains(search)
                    || $0.outcome.localizedCaseInsensitiveContains(search)
            }
            VStack(spacing: 16) {
                HStack(spacing: 14) {
                    searchField("Cerca per percorso o esito", text: $search)
                    Button { NSWorkspace.shared.activateFileViewerSelecting([Journal().file]) } label: {
                        Label("Mostra nel Finder", systemImage: "folder")
                    }.controlSize(.large)
                }
                if entries.isEmpty {
                    EmptyState(symbol: "magnifyingglass", title: "Nessuna voce trovata",
                               detail: "Prova con un altro percorso o esito.") {
                        Button("Mostra tutte") { search = "" }
                    }
                } else {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            ForEach(entries) { entry in
                                HistoryRow(entry: entry)
                                if entry.id != entries.last?.id { Divider().padding(.leading, 67) }
                            }
                        }
                    }.clipShape(RoundedRectangle(cornerRadius: 16)).surface()
                }
                Label("Fino a 500 voci locali, dalla più recente.", systemImage: "lock")
                    .font(.subheadline).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

private struct HistoryRow: View {
    let entry: LogEntry

    private var status: (name: String, tint: Color) {
        switch entry.outcome {
        case "Nel Cestino": ("trash", .lagoon)
        case "Confermato": ("checkmark", .iris)
        default: ("exclamationmark.triangle", .orange)
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 13) {
            SymbolTile(name: status.name, tint: status.tint, side: 36)
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text(entry.outcome).font(.headline)
                    Spacer()
                    Text(entry.date.formatted(date: .abbreviated, time: .standard))
                        .monospacedDigit().foregroundStyle(.secondary).font(.subheadline)
                }
                Text(entry.path).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                if !entry.detail.isEmpty {
                    Text(entry.detail).font(.subheadline).foregroundStyle(.secondary).textSelection(.enabled)
                }
            }
        }.padding(.horizontal, 18).padding(.vertical, 15)
    }
}
