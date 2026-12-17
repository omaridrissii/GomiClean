import SwiftUI
import GomiCleanCore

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
                    Button("Change Folder…") { store.chooseFolder() }
                    Button { store.findLarge(in: folder) } label: {
                        Label("Scan again", systemImage: "arrow.clockwise")
                    }.labelStyle(.iconOnly).help("Scan again")
                }
                Results(store: store, review: review)
            }
        } else {
            EmptyState(symbol: "folder.fill", title: "Find large files",
                       detail: "Choose a personal folder such as Downloads.\nLibrary, Applications, and packages are excluded.") {
                HStack(spacing: 16) {
                    threshold
                    Button("Choose Folder…") { store.chooseFolder() }.prominent()
                }.controlSize(.large)
            }
        }
    }

    private var threshold: some View {
        Picker("Min.", selection: $store.minimumMB) {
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
                        Label("Back", systemImage: "chevron.left")
                    }.keyboardShortcut(.cancelAction)
                    Divider().frame(height: 22)
                    AppIcon(url: app.url)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(app.name).font(.title3.weight(.semibold))
                        Text(app.bundleID).foregroundStyle(.secondary)
                    }.lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Text(sizeText(review.bytes)).font(.title3.weight(.semibold)).monospacedDigit()
                        .help("Size of the app and related files")
                }
                Text("Select the app first. Check related folders in Finder before including them. They may contain projects and settings.")
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true).lineSpacing(2)
                Results(store: store, review: review)
            } else if let apps = store.apps {
                catalog(apps)
            } else {
                EmptyState(symbol: "square.stack.3d.up", title: "Installed apps",
                           detail: "Refresh the list to review apps and related files.") {
                    Button("Show Apps") { store.refreshApps() }.prominent()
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
                searchField("Name or bundle ID", text: $store.search)
                Picker("Applications", selection: $availableOnly) {
                    Text("All (\(matches.count))").tag(false)
                    Text("Eligible (\(available.count))").tag(true)
                }.labelsHidden().pickerStyle(.segmented).frame(width: 245)
                Button { store.refreshApps() } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }.labelStyle(.iconOnly).controlSize(.large).help("Refresh list")
            }
            if visible.isEmpty {
                EmptyState(symbol: "magnifyingglass", title: "No apps found",
                           detail: "Change your search or refresh the list.") {
                    if !store.search.isEmpty || availableOnly {
                        Button("Show All") { store.search = ""; availableOnly = false }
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
                                    Button("Review") { store.analyze(app) }
                                        .accessibilityLabel("Review \(app.name)")
                                }
                            }.padding(.horizontal, 18).frame(height: 65).modifier(RowHighlight())
                            if app.id != visible.last?.id { Divider().padding(.leading, 70) }
                        }
                    }
                }.clipShape(RoundedRectangle(cornerRadius: 16)).surface()
                Label("If the app has its own uninstaller, use it to remove services and extensions too.",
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
                Label("Clear search", systemImage: "xmark.circle.fill")
            }.labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(.secondary).help("Clear search")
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
                    Label("Partial scan · View warnings", systemImage: "exclamationmark.triangle")
                }.sheet(isPresented: $issues) {
                    VStack(alignment: .leading, spacing: 16) {
                        Text("Partial scan").font(.title2.bold())
                        Text("If access is denied, check Permissions.").foregroundStyle(.secondary)
                        List(review.issues.indices, id: \.self) { i in
                            Text(review.issues[i]).textSelection(.enabled).padding(.vertical, 4)
                        }
                        HStack {
                            Spacer()
                            Button("Close") { issues = false }.keyboardShortcut(.cancelAction)
                        }
                    }.padding(24).frame(width: 550, height: 380)
                }
            }
            if review.items.isEmpty {
                EmptyState(symbol: "magnifyingglass", title: "No files found",
                           detail: "No files in the scanned locations match your criteria.") { EmptyView() }
            } else {
                let visible = store.search.isEmpty ? review.items : review.items.filter {
                    $0.url.path.localizedCaseInsensitiveContains(store.search)
                }
                if review.app == nil {
                    HStack(spacing: 14) {
                        searchField("Filter by name or path", text: $store.search)
                        Text("\(visible.count) of \(review.items.count) files").foregroundStyle(.secondary)
                        Text(sizeText(review.bytes)).font(.headline).help("Total size of matching files")
                    }
                }
                if visible.isEmpty {
                    EmptyState(symbol: "magnifyingglass", title: "No results",
                               detail: "Change the filter to find other files.") {
                        Button("Show All Files") { store.search = "" }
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
                    Text(count == 1 ? "1 selected" : "\(count) selected")
                    if hidden > 0 {
                        Text(hidden == 1 ? "· 1 hidden by filter" : "· \(hidden) hidden by filter")
                    }
                }.font(.subheadline).foregroundStyle(.secondary)
            }
            if count > 0 {
                Button("Deselect All") { store.selection = [] }.buttonStyle(.link)
            }
            Spacer()
            Button("Review Selection…") { store.ask(review) }.prominent()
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
                .help(enabled ? item.url.path : "Select the app first")
            Text(item.modified, format: .dateTime.day().month().year()).font(.subheadline)
                .foregroundStyle(.secondary).fixedSize()
            Text(sizeText(item.bytes)).monospacedDigit().fontWeight(.medium)
                .frame(minWidth: 75, alignment: .trailing).fixedSize()
            Button { NSWorkspace.shared.activateFileViewerSelecting([item.url]) } label: {
                Label("Show in Finder", systemImage: "magnifyingglass")
            }.labelStyle(.iconOnly).buttonStyle(.borderless).help("Show in Finder")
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
                    Text("Move to Trash?").font(.title2.bold())
                    let count = pending.items.count
                    Text("\(count == 1 ? "1 item" : "\(count) items") · \(sizeText(pending.total))")
                        .monospacedDigit().foregroundStyle(.secondary)
                }
            }
            Text(pending.review.app != nil
                 ? "Selected folders will move with all their contents, including any documents and settings."
                 : "Changes to a synced folder may affect other devices. Check the files before confirming.")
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
            Text("GomiClean won’t empty the Trash.").foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Move to Trash", role: .destructive) { store.confirm(pending) }
                    .buttonStyle(.borderedProminent).tint(.red)
            }.controlSize(.large)
        }.padding(24).frame(width: 550, height: 440)
    }
}
