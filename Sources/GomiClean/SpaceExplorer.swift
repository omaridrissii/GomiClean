import SwiftUI
import GomiCleanCore

struct SpaceExplorer: View {
    @Bindable var store: Store
    @State private var trail = [String]()
    @State private var rows = [SpaceMap.Entry]()
    @State private var compare = false
    @State private var issues = false
    @Environment(\.accessibilityReduceMotion) private var reduced

    var body: some View {
        if let map = store.map {
            VStack(spacing: 14) {
                HStack {
                    Button { trail.removeLast() } label: { Image(systemName: "chevron.left") }
                        .disabled(trail.isEmpty).accessibilityLabel("Go up one folder")
                    Button(map.root.lastPathComponent) { trail = [] }.buttonStyle(.link)
                    if !trail.isEmpty {
                        Text("›  " + trail.joined(separator: "  ›  ")).truncationMode(.middle)
                    }
                    Spacer()
                    if !map.review.issues.isEmpty {
                        Button("Partial map") { issues = true }.foregroundStyle(.orange)
                    }
                    Button("Find Duplicates") { compare = true }
                        .disabled(!store.selection.isEmpty || rows.isEmpty)
                        .help("Clear your selection before comparing all mapped files")
                    Button("Change Folder…") { store.chooseFolder() }
                    Button { store.mapFolder(map.root) } label: { Image(systemName: "arrow.clockwise") }
                        .accessibilityLabel("Refresh map")
                }.lineLimit(1)
                if rows.isEmpty {
                    EmptyState(symbol: "folder", title: "No eligible files", detail: "Try a different personal folder.") { EmptyView() }
                } else {
                    GeometryReader { proxy in
                        HStack(spacing: 14) {
                            fileList.frame(width: min(335, proxy.size.width * 0.41))
                            bubbles
                        }
                    }
                }
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        let chosen = map.review.items.filter { store.selection.contains($0.id) }
                        Text("\(chosen.count) selected · \(sizeText(chosen.reduce(0) { $0 + $1.bytes }))").font(.headline)
                        Text("Selection spans the entire map.").foregroundStyle(.secondary).font(.caption)
                    }
                    Spacer()
                    Button("Clear") { store.selection.removeAll() }.disabled(store.selection.isEmpty)
                    Button("Review Selection") { store.ask(map.review) }.prominent().disabled(store.selection.isEmpty)
                }
            }
            .onChange(of: trail, initial: true) { rows = map.children(at: trail) }
            .alert("Compare files in this map?", isPresented: $compare) {
                Button("Compare") { store.compareCopies() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("GomiClean will read same-size files throughout this map and compare their contents locally. This may take a while. No files are selected automatically.")
            }
            .sheet(item: $store.copies) { copies in CopyReview(store: store, result: copies) }
            .sheet(isPresented: $issues) {
                VStack(alignment: .leading) {
                    Text("Partial map").font(.title2.bold())
                    List(map.review.issues.indices, id: \.self) { Text(map.review.issues[$0]).textSelection(.enabled) }
                    Button("Done") { issues = false }.keyboardShortcut(.defaultAction)
                }.frame(width: 490, height: 300).padding()
            }
        } else {
            EmptyState(symbol: "circle.hexagongrid", title: "Where does your space go?",
                       detail: "Choose a personal folder to compare file sizes and explore subfolders.\nOnly eligible local files are counted. Nothing is selected automatically.") {
                Button("Choose Folder…") { store.chooseFolder() }.prominent()
            }
        }
    }

    private func activate(_ item: SpaceMap.Entry) {
        if item.isFolder { trail.append(item.id.lastPathComponent) }
        else if store.selection.remove(item.id) == nil { store.selection.insert(item.id) }
    }

    private var fileList: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(sizeText(rows.reduce(0) { $0 + $1.bytes })).font(.title.bold())
            Text("\(rows.reduce(0) { $0 + $1.count }) files mapped").foregroundStyle(.secondary)
            Divider()
            ScrollView {
                LazyVStack(spacing: 3) {
                    ForEach(rows) { item in
                        Button { activate(item) } label: {
                            HStack(spacing: 7) {
                                Image(systemName: item.isFolder ? "folder.fill" : store.selection.contains(item.id) ? "checkmark.square.fill" : "square")
                                    .foregroundStyle(item.isFolder ? Color.blue : Color.accentColor)
                                Text(item.id.lastPathComponent).truncationMode(.middle)
                                Spacer(minLength: 0)
                                Text(sizeText(item.bytes)).font(.caption.monospacedDigit()).foregroundStyle(.secondary).fixedSize()
                                if item.isFolder { Image(systemName: "chevron.right").font(.caption2) }
                            }.lineLimit(1).padding(.horizontal, 5).frame(height: 34)
                                .background(Color.iris.opacity(store.selection.contains(item.id) ? 0.13 : 0), in: RoundedRectangle(cornerRadius: 8))
                                .contentShape(Rectangle())
                        }.buttonStyle(.plain).help(item.id.path)
                            .accessibilityAddTraits(store.selection.contains(item.id) ? .isSelected : [])
                            .contextMenu { Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([item.id]) } }
                    }
                }
            }
        }.padding(14).surface()
    }

    private var bubbles: some View {
        VStack {
            Text("Largest items").font(.headline).padding(.top, 16)
            GeometryReader { proxy in
                let side = min(proxy.size.width, proxy.size.height)
                let center = CGPoint(x: proxy.size.width / 2, y: proxy.size.height / 2)
                let top = Double(max(1, rows.first?.bytes ?? 1))
                ForEach(Array(rows.prefix(7).enumerated()), id: \.element.id) { index, item in
                    let angle = Double(index - 1) * 2 * Double.pi / Double(max(1, min(6, rows.count - 1))) - Double.pi / 2
                    let orbit = index == 0 ? 0 : side * 0.345
                    let diameter = side * (index == 0 ? 0.36 : 0.17 + 0.13 * sqrt(Double(item.bytes) / top))
                    bubble(item, index: index, diameter: diameter)
                        .position(x: center.x + orbit * cos(angle), y: center.y + orbit * sin(angle))
                }
            }.animation(reduced ? nil : .easeInOut(duration: 0.23), value: trail)
            Text("Open a folder or select a file · Top \(min(rows.count, 7)) of \(rows.count)")
                .font(.caption).foregroundStyle(.secondary).padding(.bottom, 15)
        }
        .background(RadialGradient(colors: [.orchid.opacity(0.17), .iris.opacity(0.04)], center: .center, startRadius: 0, endRadius: 300),
                    in: RoundedRectangle(cornerRadius: 18))
    }

    private func bubble(_ item: SpaceMap.Entry, index: Int, diameter: CGFloat) -> some View {
        let selected = store.selection.contains(item.id)
        let tint: Color = selected ? .lagoon : [Color.iris, .blue, .orchid, .teal, .indigo, .purple, .cyan][index]
        return Button { activate(item) } label: {
            VStack(spacing: 3) {
                Image(systemName: selected ? "checkmark.circle.fill" : item.isFolder ? "folder.fill" : "doc.fill")
                    .foregroundStyle(tint.gradient).font(.system(size: min(32, diameter * 0.22)))
                Text(item.id.lastPathComponent).font(.system(size: min(13, diameter * 0.13), weight: .medium)).truncationMode(.middle)
                Text(sizeText(item.bytes)).font(.system(size: min(12, diameter * 0.12), weight: .bold))
            }.lineLimit(1).padding(.horizontal, diameter * 0.1).frame(width: diameter, height: diameter)
                .background(LinearGradient(colors: [tint.opacity(0.07), tint.opacity(0.35)], startPoint: .top, endPoint: .bottom), in: Circle())
                .overlay(Circle().stroke(tint.opacity(selected ? 1 : 0.4), lineWidth: selected ? 3 : 1))
                .contentShape(Circle())
        }.buttonStyle(.plain).help(item.id.path).accessibilityHidden(true)
    }
}

private struct CopyReview: View {
    let store: Store
    let result: SpaceMap.Copies
    @State private var marked: Set<URL> = []
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(result.groups.isEmpty ? "No matches found" : "Matching file contents").font(.title2.bold())
            Text("Compared mapped files only. Names, tags and other metadata can differ. Keep at least one file in each group.")
                .fixedSize(horizontal: false, vertical: true)
            if result.skipped > 0 { Text("Skipped \(result.skipped) unreadable or changed files.").foregroundStyle(.orange) }
            List {
                ForEach(result.groups.indices, id: \.self) { i in
                    let group = result.groups[i]
                    let remaining = group.lazy.filter { !marked.contains($0.id) }.prefix(2).count
                    Section("Group \(i + 1) · \(group.count) files · \(sizeText(group[0].bytes)) each") {
                        ForEach(group) { item in
                            HStack {
                                Toggle(shortPath(item.url), isOn: Binding(get: { marked.contains(item.id) }, set: {
                                    if $0 { marked.insert(item.id) } else { marked.remove(item.id) }
                                })).toggleStyle(.checkbox).disabled(remaining <= 1 && !marked.contains(item.id))
                                Spacer()
                                Button { NSWorkspace.shared.activateFileViewerSelecting([item.url]) } label: {
                                    Image(systemName: "magnifyingglass")
                                }.buttonStyle(.borderless).accessibilityLabel("Show in Finder")
                            }
                        }
                    }
                }
            }
            HStack {
                Spacer()
                Button("Close") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Select in Map (\(marked.count))") { store.selection = marked; dismiss() }
                    .disabled(marked.isEmpty).buttonStyle(.borderedProminent)
            }
        }.padding(24).frame(width: 590, height: 465)
    }
}
