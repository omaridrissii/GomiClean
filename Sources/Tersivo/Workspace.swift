import SwiftUI
import TersivoCore

extension Color {
    static let iris = Color(red: 0.27, green: 0.36, blue: 0.93)
    static let lagoon = Color(red: 0.04, green: 0.66, blue: 0.63)
    static let orchid = Color(red: 0.60, green: 0.36, blue: 0.90)
    static let panel = Color(nsColor: .controlBackgroundColor)
    static let canvas = Color(nsColor: .windowBackgroundColor)
}

extension View {
    func surface(_ corner: CGFloat = 16) -> some View {
        self.background(Color.panel, in: RoundedRectangle(cornerRadius: corner))
            .overlay(RoundedRectangle(cornerRadius: corner).strokeBorder(.primary.opacity(0.08)))
            .shadow(color: .black.opacity(0.025), radius: 5, y: 2)
    }

    func prominent() -> some View {
        self.buttonStyle(.borderedProminent).controlSize(.large).tint(.iris)
    }
}

struct Workspace: View {
    @State var store = Store()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        @Bindable var model = store
        HStack(spacing: 0) {
            Sidebar(store: store).frame(width: 213)
            Divider()
            VStack(spacing: 22) {
                HStack(spacing: 12) {
                    Text(store.page.rawValue).font(.system(size: 27, weight: .bold))
                    Spacer()
                    if store.page == .overview {
                        if let battery = store.metrics.batteryPercent {
                            Label("\(battery)%", systemImage: store.metrics.charging == true
                                  ? "battery.100.bolt" : "battery.\(Int((Double(battery) / 25).rounded()) * 25)")
                                .font(.system(size: 13, weight: .medium)).foregroundStyle(.secondary)
                                .help(store.metrics.charging == true ? "In carica" : "Livello della batteria")
                            Divider().frame(height: 15)
                        }
                        Label("Questo Mac", systemImage: "desktopcomputer").foregroundStyle(.secondary)
                    } else if store.page != .access {
                        Button { store.show(.access) } label: { Label("Permessi", systemImage: "lock.shield") }
                            .buttonStyle(.plain).foregroundStyle(.secondary).disabled(store.job != nil)
                    }
                }
                .frame(height: 36)

                Group {
                    if let job = store.job {
                        VStack(spacing: 14) {
                            ProgressView().controlSize(.large)
                            Text(job).font(.title3.bold())
                            if store.processed > 0 {
                                Text("\(store.processed.formatted()) elementi esaminati").foregroundStyle(.secondary)
                            }
                            if !store.writing {
                                Button("Annulla") { store.cancel() }.keyboardShortcut(.cancelAction)
                            }
                        }
                    } else {
                        switch store.page {
                        case .overview: Overview(store: store)
                        case .clean, .large: FileBrowser(store: store)
                        case .apps: Applications(store: store)
                        case .access: Permissions()
                        case .history: History(store: store)
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: store.page)
            }
            .padding(.horizontal, 32).padding(.top, 40).padding(.bottom, 28)
            .background(Color.canvas)
        }
        .ignoresSafeArea(.container, edges: .top)
        .frame(minWidth: 930, minHeight: 655)
        .tint(.iris)
        .alert(item: $model.notice) { message in
            Alert(title: Text(message.title), message: Text(message.message), dismissButton: .default(Text("OK")))
        }
        .sheet(item: $model.request) { request in Confirmation(store: store, pending: request) }
    }
}

private struct Sidebar: View {
    let store: Store

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 8) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 43, height: 43)
                Text("Tersivo").font(.system(size: 22, weight: .bold, design: .rounded))
            }
            .padding(.leading, 5).padding(.bottom, 25)
            item(.overview)
            Text("Strumenti").font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary)
                .padding(.top, 21).padding(.leading, 13).padding(.bottom, 4)
            item(.clean)
            item(.apps)
            item(.large)
            Spacer()
            Divider().padding(.horizontal, 10).padding(.bottom, 9)
            item(.history)
            item(.access)
        }
        .padding(.horizontal, 14).padding(.top, 46).padding(.bottom, 23)
        .background(.regularMaterial)
        .disabled(store.job != nil)
    }

    private func item(_ page: Page) -> some View {
        let active = store.page == page
        return Button { store.show(page) } label: {
            HStack(spacing: 11) {
                Image(systemName: page.symbol).font(.system(size: 15)).frame(width: 20)
                Text(page.rawValue).font(.system(size: 14, weight: active ? .semibold : .medium))
                Spacer()
            }
            .padding(.horizontal, 12).frame(height: 39)
            .foregroundStyle(active ? Color.white : Color.primary.opacity(0.83))
            .background(active ? Color.iris : Color.clear, in: RoundedRectangle(cornerRadius: 10))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(active ? [.isSelected] : [])
    }
}

struct SymbolTile: View {
    let name: String
    let tint: Color
    var side: CGFloat = 40

    var body: some View {
        Image(systemName: name).font(.system(size: side * 0.45, weight: .medium))
            .foregroundStyle(tint).frame(width: side, height: side)
            .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: side * 0.29))
    }
}
