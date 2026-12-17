import SwiftUI
import GomiCleanCore

extension Color {
    init(hex: Int) {
        self.init(red: Double(hex >> 16) / 255, green: Double((hex >> 8) & 255) / 255,
                  blue: Double(hex & 255) / 255)
    }

    static let iris = Color(hex: 0x4556DB)
    static let lagoon = Color(hex: 0x119C90)
    static let orchid = Color(hex: 0x9161D8)
    static let panel = Color(nsColor: .controlBackgroundColor)
    static let canvas = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ?
            NSColor(white: 0.095, alpha: 1) : NSColor(srgbRed: 0.968, green: 0.974, blue: 0.989, alpha: 1)
    })
}

extension View {
    func surface(_ corner: CGFloat = 16) -> some View {
        self.background(Color.panel, in: RoundedRectangle(cornerRadius: corner))
            .overlay(RoundedRectangle(cornerRadius: corner).strokeBorder(.primary.opacity(0.075)))
            .shadow(color: .black.opacity(0.03), radius: 5, y: 2)
    }

    func prominent() -> some View {
        self.buttonStyle(.borderedProminent).controlSize(.large).tint(.iris)
    }
}

struct Workspace: View {
    let store: Store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        @Bindable var model = store
        HStack(spacing: 0) {
            Sidebar(store: store).frame(width: 215)
            Divider()
            Group {
                if store.page == .overview {
                    Overview(store: store)
                } else {
                    secondaryPage
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.canvas)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: store.page)
        }
        .ignoresSafeArea(.container, edges: .top)
        .frame(minWidth: 940, minHeight: 670)
        .tint(.iris)
        .alert(item: $model.notice) { message in
            Alert(title: Text(message.title), message: Text(message.message), dismissButton: .default(Text("OK")))
        }
        .sheet(item: $model.request) { request in Confirmation(store: store, pending: request) }
    }

    private var secondaryPage: some View {
        VStack(alignment: .leading, spacing: 22) {
            Text(store.page.rawValue).font(.system(size: 28, weight: .bold)).accessibilityAddTraits(.isHeader)
            Group {
                if let job = store.job {
                    VStack(spacing: 16) {
                        ProgressView().controlSize(.large)
                        Text(job).font(.title3.bold())
                        if store.processed > 0 {
                            Text("\(store.processed.formatted()) items checked").foregroundStyle(.secondary)
                        }
                        if !store.writing {
                            Button("Cancel") { store.cancel() }.keyboardShortcut(.cancelAction)
                        }
                    }
                } else {
                    switch store.page {
                    case .overview: EmptyView()
                    case .space: SpaceExplorer(store: store)
                    case .large: FileBrowser(store: store)
                    case .apps: Applications(store: store)
                    case .access: Permissions()
                    case .history: History(store: store)
                    }
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(.horizontal, 32).padding(.top, 40).padding(.bottom, 26)
    }
}

private struct Sidebar: View {
    let store: Store
    @Namespace private var selection
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 9) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 42, height: 42)
                Text("GomiClean").font(.system(size: 21, weight: .bold, design: .rounded))
            }
            .padding(.leading, 7).padding(.bottom, 25)
            item(.overview)
            Text("Tools").font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary)
                .padding(.top, 22).padding(.leading, 13).padding(.bottom, 4)
            item(.apps)
            item(.large)
            item(.space)
            Spacer()
            Divider().padding(.horizontal, 10).padding(.bottom, 10)
            item(.history)
            item(.access)
            SettingsLink {
                Label("Settings", systemImage: "gearshape")
                    .font(.system(size: 14, weight: .medium))
                    .padding(.horizontal, 13).frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
                    .contentShape(Rectangle())
            }.buttonStyle(SidebarStyle()).help("Settings (⌘,)")
        }
        .padding(.horizontal, 14).padding(.top, 47).padding(.bottom, 24)
        .background(Color.iris.opacity(scheme == .dark ? 0.045 : 0.038))
        .background(.regularMaterial)
        .animation(reduceMotion ? nil : .snappy(duration: 0.26), value: store.page)
    }

    private func item(_ page: Page) -> some View {
        let active = store.page == page
        let accent = scheme == .dark ? Color(hex: 0xAFBBFF) : Color(hex: 0x3447BE)
        return Button { store.show(page) } label: {
            HStack(spacing: 11) {
                Image(systemName: page.symbol).font(.system(size: 15)).frame(width: 20)
                Text(page.rawValue).font(.system(size: 14, weight: active ? .semibold : .medium))
                Spacer()
            }
            .padding(.horizontal, 13).frame(height: 40)
            .foregroundStyle(active ? accent : Color.primary.opacity(0.82))
            .background {
                if active {
                    RoundedRectangle(cornerRadius: 11).fill(Color.iris.opacity(scheme == .dark ? 0.27 : 0.115))
                        .matchedGeometryEffect(id: "selection", in: selection)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(SidebarStyle())
        .disabled(store.job != nil)
        .accessibilityAddTraits(active ? [.isSelected] : [])
    }
}

private struct SidebarStyle: ButtonStyle {
    @State private var hovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(.primary.opacity(configuration.isPressed ? 0.08 : (hovered ? 0.04 : 0)),
                        in: RoundedRectangle(cornerRadius: 11))
            .onHover { hovered = $0 }
            .animation(.easeOut(duration: 0.14), value: hovered)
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
