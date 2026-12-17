import SwiftUI
import TersivoCore

private extension Kind {
    var presentation: (title: String, symbol: String, tint: Color, detail: String) {
        switch self {
        case .cache:
            ("Cache delle app", "square.3.layers.3d", .iris,
             "File di almeno 7 giorni. La ricostruzione delle cache può richiedere nuovi download.")
        case .systemCache:
            ("Cache di sistema", "internaldrive", .blue,
             "Solo file di tua proprietà in /Library/Caches. Verifica gli elementi condivisi con altre app.")
        case .log:
            ("Registri", "doc.text", .orchid,
             "Log di almeno 30 giorni. Conservali se stai diagnosticando un problema.")
        case .temporary:
            ("File temporanei", "clock", .lagoon,
             "File .tmp e .temp di almeno 7 giorni. Chiudi le app interessate prima di procedere.")
        case .large:
            ("File grandi", "folder", .orange,
             "File da 500 MB in Download. Verifica gli originali e le eventuali copie sincronizzate.")
        case .orphan:
            ("Possibili residui", "puzzlepiece.extension", .pink,
             "Preferenze di almeno 30 giorni senza un’app identificata. Potrebbero essere ancora utili.")
        default:
            (rawValue, "doc", .secondary, "")
        }
    }
}

struct Summary: View {
    let store: Store
    let plan: SmartPlan
    @State private var expanded: Set<Kind> = []
    @State private var issues = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var review: Review { plan.report.review }

    var body: some View {
        VStack(spacing: 0) {
            header.padding(.bottom, 18)
            if review.items.isEmpty {
                EmptyState(symbol: review.issues.isEmpty ? "checkmark" : "exclamationmark.triangle",
                           title: "Nessun file da proporre",
                           detail: "Non ci sono elementi da spostare nelle posizioni esaminate.") {
                    Button("Fine") { store.resetScan() }.buttonStyle(ActionStyle(compact: true))
                }
            } else {
                HStack(spacing: 12) {
                    Text("Risultati").font(.headline)
                    Text("·  \(review.items.count.formatted()) file").foregroundStyle(.secondary)
                    Spacer()
                    Button("Solo suggeriti") { store.plan?.restoreSuggestions() }
                        .disabled(plan.selected == plan.report.suggested)
                    Divider().frame(height: 13)
                    Button("Deseleziona tutto") { store.plan?.clear() }.disabled(plan.selected.isEmpty)
                }.buttonStyle(.link).padding(.bottom, 12)

                categories
                footer.padding(.top, 20)
            }
        }
        .padding(.horizontal, 32).padding(.top, 38).padding(.bottom, 26)
        .frame(maxWidth: 1050, maxHeight: 850)
        .sheet(isPresented: $issues) {
            VStack(alignment: .leading, spacing: 15) {
                Text("Scansione parziale").font(.title2.bold())
                Text("Alcuni percorsi o file sono stati esclusi. Puoi controllare i permessi e ripetere la scansione.")
                    .foregroundStyle(.secondary)
                List(review.issues.indices, id: \.self) { i in
                    Text(review.issues[i]).textSelection(.enabled).padding(.vertical, 4)
                }
                HStack {
                    Button("Permessi") { issues = false; store.show(.access) }
                    Spacer()
                    Button("Chiudi") { issues = false }.keyboardShortcut(.cancelAction)
                }
            }.padding(24).frame(width: 580, height: 410)
        }
    }

    private var header: some View {
        let m = plan.report.metrics
        return VStack(alignment: .leading, spacing: 15) {
            HStack {
                Text("Riepilogo scansione").font(.system(size: 26, weight: .bold)).accessibilityAddTraits(.isHeader)
                Spacer()
                if !review.issues.isEmpty {
                    Button { issues = true } label: {
                        Label("Scansione parziale", systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                    }.buttonStyle(.plain)
                }
                Button { store.scan() } label: { Label("Ripeti", systemImage: "arrow.clockwise") }
                    .help("Avvia una nuova scansione")
                Button { store.resetScan() } label: { Image(systemName: "xmark") }
                    .help("Chiudi il riepilogo").accessibilityLabel("Chiudi il riepilogo")
            }
            HStack(alignment: .center, spacing: 20) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Spazio recuperabile stimato").font(.system(size: 13, weight: .medium)).foregroundStyle(.secondary)
                    ByteCounter(bytes: review.bytes)
                        .font(.system(size: 35, weight: .bold, design: .rounded))
                }
                Spacer()
                snapshot("CPU", "cpu", m.cpuPercent.map { "\(Int($0.rounded()))%" } ?? "—")
                Divider().frame(height: 36)
                snapshot("Memoria", "memorychip", sizeText(m.memoryUsed))
            }
            .padding(.vertical, 15).padding(.horizontal, 20)
            .background(LinearGradient(colors: [Color.iris.opacity(0.13), Color.orchid.opacity(0.06)],
                                       startPoint: .leading, endPoint: .trailing), in: RoundedRectangle(cornerRadius: 16))
        }
    }

    private func snapshot(_ title: String, _ symbol: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: symbol).font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
            Text(value).font(.system(size: 18, weight: .semibold, design: .rounded))
        }.frame(minWidth: 75, alignment: .leading).help("Lettura durante la scansione")
    }

    private var categories: some View {
        GeometryReader { proxy in
            let height = max(55, floor(proxy.size.height / CGFloat(plan.groups.count)) - 1)
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(plan.groups) { group in
                        groupHeader(group, height: height)
                        if expanded.contains(group.id) {
                            Text(group.id.presentation.detail).font(.callout).foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 22).padding(.bottom, 10)
                            ForEach(group.items) { candidate in
                                FileChoice(item: candidate, checked: plan.selected.contains(candidate.id),
                                           suggested: plan.report.suggested.contains(candidate.id)) {
                                    store.plan?.toggle(candidate.id)
                                }
                            }
                        }
                        if group.id != plan.groups.last?.id { Divider().padding(.leading, 50) }
                    }
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 16)).surface()
    }

    private func groupHeader(_ group: SmartPlan.Group, height: CGFloat) -> some View {
        let kind = group.id
        let info = kind.presentation
        let count = plan.count(in: kind)
        let isOpen = expanded.contains(kind)
        let selectable = count > 0 || group.suggestedCount > 0
        return HStack(spacing: 13) {
            if selectable {
                checkButton(count > 0, partial: count > 0 && count < group.items.count,
                            label: count == 0 ? "Seleziona suggeriti in \(info.title)" : "Deseleziona \(info.title)") {
                    store.plan?.toggleGroup(kind)
                }
            } else {
                Image(systemName: group.items.isEmpty ? "minus" : "hand.raised")
                    .foregroundStyle(.secondary).frame(width: 19).help("Esamina i file singolarmente")
            }
            Button {
                withAnimation(reduceMotion ? nil : .snappy(duration: 0.22)) {
                    if isOpen { expanded.remove(kind) } else { expanded.insert(kind) }
                }
            } label: {
                HStack(spacing: 12) {
                    SymbolTile(name: info.symbol, tint: info.tint, side: 34)
                    Text(info.title).font(.system(size: 14, weight: .semibold))
                    Spacer(minLength: 4)
                    Group {
                        if group.items.isEmpty { Text("Nessun file") }
                        else if count == 1 && group.items.count == 1 { Text("1 selezionato") }
                        else if count > 0 { Text("Selezionati · \(count.formatted()) di \(group.items.count.formatted())") }
                        else if group.suggestedCount == 0 { Text("Da verificare · \(group.items.count.formatted())") }
                        else { Text("\(group.items.count.formatted()) file") }
                    }.font(.system(size: 12)).foregroundStyle(.secondary)
                    Text(sizeText(group.bytes)).fontWeight(.medium).monospacedDigit()
                        .frame(minWidth: 80, alignment: .trailing)
                    Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold))
                        .rotationEffect(.degrees(isOpen ? 90 : 0)).frame(width: 14)
                        .foregroundStyle(.secondary).opacity(group.items.isEmpty ? 0 : 1)
                }
                .lineLimit(1).minimumScaleFactor(0.85).frame(height: height).contentShape(Rectangle())
            }
            .buttonStyle(.plain).disabled(group.items.isEmpty)
            .help(info.detail)
        }
        .padding(.horizontal, 18).modifier(RowHighlight())
    }

    private var footer: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 7) {
                    ByteCounter(bytes: plan.selectedBytes).font(.system(size: 20, weight: .semibold, design: .rounded))
                    Text(plan.selected.count == 1 ? "·  1 selezionato" : "·  \(plan.selected.count.formatted()) selezionati")
                        .foregroundStyle(.secondary)
                }
                if plan.manualCount > 0 {
                    Text(plan.manualCount == 1 ? "Sposterai nel Cestino anche un elemento scelto manualmente."
                         : "Sposterai nel Cestino anche \(plan.manualCount) elementi scelti manualmente.")
                        .font(.callout).fixedSize(horizontal: false, vertical: true)
                } else {
                    Text("Solo i file selezionati verranno spostati nel Cestino.").font(.callout).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 4)
            Button { store.cleanNow() } label: { Label("Pulisci ora", systemImage: "trash") }
                .buttonStyle(ActionStyle(compact: true)).disabled(plan.selected.isEmpty)
                .accessibilityHint("Conferma e sposta i file selezionati nel Cestino")
        }
    }
}

private struct RowHighlight: ViewModifier {
    @State private var hovered = false
    func body(content: Content) -> some View {
        content.background(Color.iris.opacity(hovered ? 0.055 : 0))
            .onHover { hovered = $0 }.animation(.easeOut(duration: 0.12), value: hovered)
    }
}

@MainActor private func checkButton(_ checked: Bool, partial: Bool = false, label: String,
                                   action: @escaping () -> Void) -> some View {
    Button(action: action) {
        Image(systemName: partial ? "minus.square.fill" : checked ? "checkmark.square.fill" : "square")
            .font(.system(size: 17)).foregroundStyle(checked ? Color.iris : Color.secondary)
            .frame(width: 19, height: 26).contentShape(Rectangle())
            .animation(.easeOut(duration: 0.13), value: checked)
    }
    .buttonStyle(.plain).help(label).accessibilityLabel(label)
    .accessibilityValue(partial ? "Parziale" : checked ? "Selezionato" : "Non selezionato")
}

private struct FileChoice: View {
    let item: Candidate
    let checked: Bool
    let suggested: Bool
    let action: () -> Void

    var body: some View {
        HStack(spacing: 13) {
            checkButton(checked, label: item.url.lastPathComponent, action: action)
            Button(action: action) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(item.url.lastPathComponent).fontWeight(.medium)
                        Text(suggested ? "Suggerito" : "Manuale").font(.caption).foregroundStyle(.secondary).fixedSize()
                    }
                    Text(shortPath(item.url)).font(.caption).foregroundStyle(.secondary)
                }
                .lineLimit(1).truncationMode(.middle).frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }.buttonStyle(.plain).help(item.url.path)
            Text(item.modified, format: .dateTime.day().month().year()).font(.caption).foregroundStyle(.secondary)
            Text(sizeText(item.bytes)).monospacedDigit().frame(minWidth: 80, alignment: .trailing)
            Button { NSWorkspace.shared.activateFileViewerSelecting([item.url]) } label: {
                Image(systemName: "magnifyingglass").frame(width: 14)
            }.buttonStyle(.plain).help("Mostra nel Finder")
        }
        .padding(.leading, 50).padding(.trailing, 18).frame(height: 54)
        .background(Color.iris.opacity(checked ? 0.05 : 0.015)).modifier(RowHighlight())
    }
}
