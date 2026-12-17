import SwiftUI
import GomiCleanCore

private extension Kind {
    var presentation: (title: String, symbol: String, tint: Color, detail: String) {
        switch self {
        case .cache:
            ("App caches", "square.3.layers.3d", .iris,
             "Files at least 7 days old. Rebuilding caches may require new downloads.")
        case .systemCache:
            ("System caches", "internaldrive", .blue,
             "Only files you own in /Library/Caches. Check items shared with other apps.")
        case .log:
            ("Logs", "doc.text", .orchid,
             "Logs at least 30 days old. Keep them if you’re troubleshooting.")
        case .temporary:
            ("Temporary files", "clock", .lagoon,
             "Files ending in .tmp or .temp that are at least 7 days old. Quit related apps before proceeding.")
        case .large:
            ("Large Files", "folder", .orange,
             "Files of 500 MB or more in Downloads. Check originals and synced copies.")
        case .orphan:
            ("Possible leftovers", "puzzlepiece.extension", .pink,
             "Preferences at least 30 days old with no matching app found. You may still need them.")
        default:
            (rawValue, "doc", .secondary, "")
        }
    }
}

struct Summary: View {
    let store: Store
    let plan: SmartPlan
    let back: () -> Void
    @State var expanded: Set<Kind> = []
    @State private var issues = false
    @State private var query = ""
    @State private var scope = SmartPlan.Scope.all
    @State private var matches: SmartPlan.Matches?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var review: Review { plan.report.review }
    private var filter: SmartPlan.Filter? { plan.filter(query: query, scope: scope) }
    private var searching: Bool { filter != nil && matches?.filter != filter }
    private var hiddenCount: Int { filter == nil ? 0 : matches?.hiddenSelectionCount ?? 0 }

    var body: some View {
        VStack(spacing: 0) {
            header.padding(.bottom, 14)
            if review.items.isEmpty {
                EmptyState(symbol: review.issues.isEmpty ? "checkmark" : "exclamationmark.triangle",
                           title: "No files to suggest",
                           detail: "There’s nothing to move in the locations scanned.") {
                    Button("Done") { store.resetScan() }.buttonStyle(ActionStyle(compact: true))
                }
            } else {
                toolbar.padding(.bottom, 12)
                if filter == nil {
                    categories(nil)
                } else if let matches, !matches.groups.isEmpty {
                    categories(matches).disabled(searching)
                } else if searching {
                    ProgressView("Filtering files…").frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    EmptyState(symbol: "magnifyingglass", title: "No matching files",
                               detail: "Try a different search or show all results.") {
                        Button("Show All Files") { query = ""; scope = .all }
                    }
                }
                footer.padding(.top, 16)
            }
        }
        .padding(.horizontal, 32).padding(.top, 38).padding(.bottom, 26)
        .frame(maxWidth: 1050, maxHeight: 850)
        .task(id: filter) {
            guard let filter else { matches = nil; return }
            if let result = try? await plan.matches(for: filter), !Task.isCancelled {
                matches = result
            }
        }
        .sheet(isPresented: $issues) {
            VStack(alignment: .leading, spacing: 15) {
                Text("Partial scan").font(.title2.bold())
                Text("Some paths or files were skipped. Check permissions and run the scan again.")
                    .foregroundStyle(.secondary)
                List(review.issues.indices, id: \.self) { i in
                    Text(review.issues[i]).textSelection(.enabled).padding(.vertical, 4)
                }
                HStack {
                    Button("Permissions") { issues = false; store.show(.access) }
                    Spacer()
                    Button("Close") { issues = false }.keyboardShortcut(.cancelAction)
                }
            }.padding(24).frame(width: 580, height: 410)
        }
    }

    private var toolbar: some View {
        HStack(spacing: 12) {
            searchField("Search by name or path", text: $query)
            Picker("Show files", selection: $scope) {
                Text("All").tag(SmartPlan.Scope.all)
                Text("Selected").tag(SmartPlan.Scope.selected)
                Text("Manual").tag(SmartPlan.Scope.manual)
            }.labelsHidden().pickerStyle(.segmented).frame(width: 208)
                .help("Manual shows files excluded from automatic suggestions and explains why.")
            Button("Suggested Only") { store.plan?.restoreSuggestions() }
                .buttonStyle(.link).fixedSize()
                .disabled(plan.manualCount == 0 && plan.selected.count == plan.report.suggested.count)
                .help("Restore suggestions in all categories, including filtered files")
            Divider().frame(height: 13)
            Button("Deselect All") { store.plan?.clear() }
                .buttonStyle(.link).fixedSize().disabled(plan.selected.isEmpty)
                .help("Clear every selection, including filtered files")
        }
    }

    private var header: some View {
        let m = plan.report.metrics
        return VStack(alignment: .leading, spacing: 15) {
            HStack {
                Button(action: back) { Image(systemName: "chevron.left") }.accessibilityLabel("Back to highlights")
                Text("Scan summary").font(.system(size: 26, weight: .bold)).accessibilityAddTraits(.isHeader)
                Spacer()
                if !review.issues.isEmpty {
                    Button { issues = true } label: {
                        Label("Partial scan", systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                    }.buttonStyle(.plain)
                }
                Button { store.scan() } label: { Label("Rescan", systemImage: "arrow.clockwise") }
                    .help("Start a new scan")
                Button { store.resetScan() } label: { Image(systemName: "xmark") }
                    .help("Close summary").accessibilityLabel("Close summary")
            }
            HStack(alignment: .center, spacing: 20) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Estimated reclaimable space · \(review.items.count.formatted()) \(review.items.count == 1 ? "file" : "files")")
                        .font(.system(size: 13, weight: .medium)).foregroundStyle(.secondary)
                    ByteCounter(bytes: review.bytes)
                        .font(.system(size: 35, weight: .bold, design: .rounded))
                }
                Spacer()
                snapshot("CPU", "cpu", m.cpuPercent.map { "\(Int($0.rounded()))%" } ?? "—")
                Divider().frame(height: 36)
                snapshot("Memory", "memorychip", sizeText(m.memoryUsed))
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
        }.frame(minWidth: 75, alignment: .leading).help("Sampled during the scan")
    }

    private func categories(_ matches: SmartPlan.Matches?) -> some View {
        let groups = matches?.groups ?? plan.groups
        return GeometryReader { proxy in
            let height = matches == nil ? max(52, floor(proxy.size.height / CGFloat(plan.groups.count)) - 1) : 52
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(groups) { group in
                        if let matches {
                            filteredHeader(group, selected: matches.count(in: group.id))
                        } else {
                            groupHeader(group, height: height)
                        }
                        if matches != nil || expanded.contains(group.id) {
                            Text(group.id.presentation.detail).font(.callout).foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 22).padding(.bottom, 10)
                            ForEach(group.items) { candidate in
                                FileChoice(item: candidate, checked: plan.selected.contains(candidate.id),
                                           reason: plan.manualReason(for: candidate)) {
                                    store.plan?.toggle(candidate.id)
                                }
                            }
                        }
                        if group.id != groups.last?.id { Divider().padding(.leading, 50) }
                    }
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 16)).surface()
    }

    /// Filtering expands every match. Keep group actions out of this view
    /// so they can never change a file outside the visible subset.
    private func filteredHeader(_ group: SmartPlan.Group, selected: Int) -> some View {
        let info = group.id.presentation
        return HStack(spacing: 12) {
            SymbolTile(name: info.symbol, tint: info.tint, side: 30)
            Text(info.title).font(.headline)
            Spacer()
            Text("\(selected.formatted()) of \(group.items.count.formatted()) selected")
                .font(.callout).foregroundStyle(.secondary)
            Text(sizeText(group.bytes)).fontWeight(.medium).monospacedDigit()
                .frame(minWidth: 80, alignment: .trailing)
        }.padding(.horizontal, 18).frame(height: 52)
            .accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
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
                            label: count == 0 ? "Select suggestions in \(info.title)" : "Deselect \(info.title)") {
                    store.plan?.toggleGroup(kind)
                }
            } else {
                Image(systemName: group.items.isEmpty ? "minus" : "hand.raised")
                    .foregroundStyle(.secondary).frame(width: 19).help("Review files individually")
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
                        if group.items.isEmpty { Text("No files") }
                        else if count == 1 && group.items.count == 1 { Text("1 selected") }
                        else if count > 0 { Text("\(count.formatted()) of \(group.items.count.formatted()) selected") }
                        else if group.suggestedCount == 0 { Text("Review · \(group.items.count.formatted())") }
                        else { Text("\(group.items.count.formatted()) files") }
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
                    Text(plan.selected.count == 1 ? "·  1 selected" : "·  \(plan.selected.count.formatted()) selected")
                        .foregroundStyle(.secondary)
                }
                if searching {
                    Text("Checking which selected files are visible…").font(.callout).foregroundStyle(.secondary)
                } else if hiddenCount > 0 {
                    HStack(spacing: 8) {
                        Text("\(hiddenCount.formatted()) selected but hidden by filters.")
                        Button("Show All Selected") { query = ""; scope = .selected }.buttonStyle(.link)
                    }.font(.callout)
                } else if plan.manualCount > 0 {
                    Text(plan.manualCount == 1 ? "One manually selected item will also move to Trash."
                         : "\(plan.manualCount) manually selected items will also move to Trash.")
                        .font(.callout).fixedSize(horizontal: false, vertical: true)
                } else {
                    Text("Only selected files will move to Trash.").font(.callout).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 4)
            Button {
                guard !searching, hiddenCount == 0 else { return }
                store.cleanNow()
            } label: { Label("Clean Now", systemImage: "trash") }
                .buttonStyle(ActionStyle(compact: true))
                .disabled(plan.selected.isEmpty || searching || hiddenCount > 0)
                .accessibilityHint("Show all selected files to confirm moving them to Trash")
        }
    }
}

private struct RowHighlight: ViewModifier {
    @State private var hovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func body(content: Content) -> some View {
        content.background(Color.iris.opacity(hovered ? 0.055 : 0))
            .onHover { hovered = $0 }.animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: hovered)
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
    .accessibilityValue(partial ? "Partial" : checked ? "Selected" : "Not selected")
}

private extension ManualReason {
    var explanation: String {
        switch self {
        case .large: "Files of 500 MB or more need review."
        case .sharedCache: "Other apps may use this shared cache."
        case .download: "This download may be your only copy."
        case .unknownPreference: "An offline app may still need these settings."
        case .multipleExtensions: "Multiple extensions make the file type unclear."
        case .unrecognizedType: "The file type may contain original work."
        case .sensitivePath: "The path suggests private or important data."
        }
    }
}

private struct FileChoice: View {
    let item: Candidate
    let checked: Bool
    let reason: ManualReason?
    let action: () -> Void

    var body: some View {
        HStack(spacing: 13) {
            checkButton(checked, label: item.url.lastPathComponent, action: action)
            Button(action: action) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(item.url.lastPathComponent).fontWeight(.medium)
                        Text(reason == nil ? "Suggested" : "Manual").font(.caption).foregroundStyle(.secondary).fixedSize()
                    }
                    Text(shortPath(item.url)).font(.caption).foregroundStyle(.secondary)
                    if let reason {
                        Text(reason.explanation).font(.caption).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                    }
                }
                .lineLimit(1).truncationMode(.middle).frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }.buttonStyle(.plain).help(item.url.path)
                .accessibilityValue(checked ? "Selected" : "Not selected")
            Text(item.modified, format: .dateTime.day().month().year()).font(.caption).foregroundStyle(.secondary)
            Text(sizeText(item.bytes)).monospacedDigit().frame(minWidth: 80, alignment: .trailing)
            Button { NSWorkspace.shared.activateFileViewerSelecting([item.url]) } label: {
                Image(systemName: "magnifyingglass").frame(width: 14)
            }.buttonStyle(.plain).help("Show in Finder").accessibilityLabel("Show \(item.url.lastPathComponent) in Finder")
        }
        .padding(.leading, 50).padding(.trailing, 18).padding(.vertical, 10)
        .background(Color.iris.opacity(checked ? 0.05 : 0.015)).modifier(RowHighlight())
    }
}
