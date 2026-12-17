import SwiftUI
import GomiCleanCore

struct Permissions: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                section("folder.fill", tint: .iris, title: "Files and Folders",
                        detail: "Smart Scan looks for large files in Downloads. If macOS denies access, check GomiClean’s permissions under Privacy & Security.",
                        anchor: "Privacy_FilesAndFolders")
                section("lock.shield.fill", tint: .orchid, title: "Full Disk Access",
                        detail: "This optional permission includes private data. Consider it only if some paths remain inaccessible. After adding GomiClean, reopen the app and scan again.",
                        anchor: "Privacy_AllFiles")
                section("hand.raised.fill", tint: .lagoon, title: "Local data",
                        detail: "GomiClean requires no administrator privileges. The activity log stays on your Mac. Control whether new entries include file paths in Settings.")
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
                        Label("Open System Settings", systemImage: "arrow.up.forward.square")
                    }.accessibilityLabel("Open \(title) in System Settings")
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
            EmptyState(symbol: "clock.arrow.circlepath", title: "No activity yet",
                       detail: "Confirmations and outcomes of moves to Trash will appear here.") { EmptyView() }
        } else {
            let entries = store.entries.filter {
                search.isEmpty || $0.path.localizedCaseInsensitiveContains(search)
                    || $0.outcome.localizedCaseInsensitiveContains(search)
            }
            VStack(spacing: 16) {
                HStack(spacing: 14) {
                    searchField("Search by path or outcome", text: $search)
                    Button { NSWorkspace.shared.activateFileViewerSelecting([Journal().file]) } label: {
                        Label("Show in Finder", systemImage: "folder")
                    }.controlSize(.large)
                }
                if entries.isEmpty {
                    EmptyState(symbol: "magnifyingglass", title: "No entries found",
                               detail: "Try a different path or outcome.") {
                        Button("Show All") { search = "" }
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
                Label("Up to 500 local entries, newest first.", systemImage: "lock")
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
        case "Moved to Trash": ("trash", .lagoon)
        case "Confirmed": ("checkmark", .iris)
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
