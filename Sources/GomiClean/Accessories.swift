import SwiftUI
import GomiCleanCore

/// The app owns one store even if its main window is closed. Accessories
/// can open the same review, but cannot create or confirm a Trash request.
@MainActor @Observable
final class Accessories: NSObject, NSPopoverDelegate {
    private let defaults: UserDefaults
    @ObservationIgnored private weak var store: Store?
    @ObservationIgnored private var openWindow: OpenWindowAction?
    @ObservationIgnored private var item: NSStatusItem?
    @ObservationIgnored private var panel: NSPanel?
    @ObservationIgnored private lazy var popover = NSPopover()

    var menuEnabled: Bool {
        didSet {
            defaults.set(menuEnabled, forKey: "menuEnabled")
            updateMenu()
        }
    }
    var monitorEnabled: Bool {
        didSet {
            defaults.set(monitorEnabled, forKey: "monitorEnabled")
            updatePanel()
        }
    }
    var redactPaths: Bool {
        didSet { defaults.set(redactPaths, forKey: "redactPaths") }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        menuEnabled = defaults.object(forKey: "menuEnabled") as? Bool ?? true
        monitorEnabled = defaults.bool(forKey: "monitorEnabled")
        redactPaths = defaults.object(forKey: "redactPaths") as? Bool ?? true
        super.init()
    }

    func attach(store: Store, openWindow: OpenWindowAction) {
        self.store = store
        self.openWindow = openWindow
        updateMenu()
        updatePanel()
    }

    private func updateMenu() {
        guard store != nil else { return }
        guard menuEnabled else {
            popover.close()
            if let item { NSStatusBar.system.removeStatusItem(item) }
            item = nil
            return
        }
        guard item == nil else { return }
        let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item = status
        status.button?.image = NSImage(systemSymbolName: "sparkles", accessibilityDescription: "GomiClean")
        status.button?.toolTip = "GomiClean — Mac Status"
        status.button?.target = self
        status.button?.action = #selector(togglePopover)
        popover.behavior = .transient
        popover.delegate = self
    }

    @objc private func togglePopover() {
        if popover.isShown { popover.close(); return }
        guard let anchor = item?.button, let store else { return }
        popover.contentViewController = NSHostingController(rootView: QuickMenu(store: store))
        popover.show(relativeTo: anchor.bounds, of: anchor, preferredEdge: .minY)
    }

    func popoverDidClose(_ notification: Notification) {
        // Release the hosting view so its sampling task stops immediately.
        popover.contentViewController = nil
    }

    func reveal(_ destination: Page? = nil, start: Bool = false) {
        popover.close()
        openWindow?(id: "main")
        NSApp.activate(ignoringOtherApps: true)
        guard let store, let destination, store.canNavigate,
              NSApp.modalWindow == nil, !NSApp.windows.contains(where: { $0.attachedSheet != nil }) else { return }
        store.show(destination)
        if start && destination == .overview && store.phase == .ready { store.scan() }
    }

    private func updatePanel() {
        guard let store else { return }
        guard monitorEnabled else {
            panel?.orderOut(nil)
            panel?.contentView = nil
            panel = nil
            return
        }
        guard panel == nil else { return }
        let window = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 312, height: 184),
                             styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        window.title = "GomiClean Live Monitor"
        window.hidesOnDeactivate = false
        window.isMovableByWindowBackground = true
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = true
        window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        let key = "GomiClean.LiveMonitor"
        if !window.setFrameUsingName(key) || !NSScreen.screens.contains(where: { $0.visibleFrame.contains(window.frame) }),
           let frame = NSScreen.main?.visibleFrame {
            window.setFrameTopLeftPoint(NSPoint(x: frame.minX + 26, y: frame.maxY - 26))
        }
        window.setFrameAutosaveName(key)
        panel = window
        let host = NSHostingView(rootView: LivePanel(store: store, windowID: ObjectIdentifier(window)))
        window.contentView = host
        window.orderFrontRegardless()
    }
}

struct QuickMenu: View {
    let store: Store

    var body: some View {
        VStack(spacing: 12) {
            StatusCard(metrics: store.metrics, updated: store.sampledAt)
                .padding(15)
                .background(.quaternary.opacity(0.55), in: RoundedRectangle(cornerRadius: 14))
            Button {
                store.accessories.reveal(.overview, start: true)
            } label: {
                Label(store.quickActionTitle, systemImage: "sparkles")
                    .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 4)
            }.buttonStyle(.borderedProminent).tint(.iris).controlSize(.large)
            VStack(spacing: 2) {
                ForEach([Page.space, .apps, .large, .history]) { page in
                    Button { store.accessories.reveal(page) } label: {
                        Label(page.rawValue, systemImage: page.symbol)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 8).frame(height: 30).contentShape(Rectangle())
                    }.buttonStyle(MenuRowStyle())
                }
                .disabled(!store.canNavigate)
            }
            Divider()
            HStack {
                Button { store.accessories.reveal() } label: {
                    Label("Open GomiClean", systemImage: "macwindow")
                }
                Spacer()
                Button { store.accessories.monitorEnabled.toggle() } label: {
                    Label(store.accessories.monitorEnabled ? "Hide Live Monitor" : "Show Live Monitor",
                          systemImage: "desktopcomputer")
                        .foregroundStyle(store.accessories.monitorEnabled ? Color.iris : Color.primary)
                }.labelStyle(.iconOnly).help("Toggle Live Monitor")
                Button { NSApp.terminate(nil) } label: {
                    Label("Quit GomiClean", systemImage: "power")
                }.labelStyle(.iconOnly).help("Quit GomiClean").disabled(store.writing)
            }.buttonStyle(.borderless)
        }
        .padding(14).frame(width: 314)
        .task { await store.monitor() }
    }
}

private struct MenuRowStyle: ButtonStyle {
    @State private var hovered = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(.primary.opacity(configuration.isPressed ? 0.12 : (hovered ? 0.07 : 0)),
                        in: RoundedRectangle(cornerRadius: 7))
            .onHover { hovered = $0 }
    }
}

struct LivePanel: View {
    let store: Store
    let windowID: ObjectIdentifier
    @State private var visible = false

    var body: some View {
        VStack(spacing: 12) {
            StatusCard(metrics: store.metrics, updated: store.sampledAt)
                .allowsHitTesting(false)
            HStack {
                Button { store.accessories.reveal() } label: {
                    Label("Open GomiClean", systemImage: "arrow.up.forward.app")
                }
                Spacer()
                Button { store.accessories.monitorEnabled = false } label: {
                    Label("Hide Live Monitor", systemImage: "xmark.circle")
                }.labelStyle(.iconOnly).help("Hide Live Monitor")
            }.buttonStyle(.borderless)
        }
        .padding(18).frame(width: 312, height: 184)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20))
        .onAppear {
            visible = NSApp.windows.first { ObjectIdentifier($0) == windowID }?.occlusionState.contains(.visible) == true
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didChangeOcclusionStateNotification)) { event in
            if let window = event.object as? NSWindow, ObjectIdentifier(window) == windowID {
                visible = window.occlusionState.contains(.visible)
            }
        }
        .task(id: visible) {
            guard visible else { return }
            await store.monitor(interval: 8)
        }
    }
}

struct Preferences: View {
    @Bindable var options: Accessories

    var body: some View {
        Form {
            Section("Quick access") {
                Toggle("Show GomiClean in the menu bar", isOn: $options.menuEnabled)
                Toggle("Show Live Monitor on the desktop", isOn: $options.monitorEnabled)
                Text("Drag the monitor to reposition it. With either option on, closing the window keeps GomiClean available. Press ⌘Q to quit.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Section("Desktop widgets") {
                Label("Mac Status", systemImage: "widget.small")
                Text("Control-click your desktop, choose Edit Widgets and search for GomiClean. The small widget shows free space. Medium also shows memory use. macOS schedules updates.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Text("If a locally signed build is missing from the gallery, use Live Monitor instead.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Section("Activity log") {
                Toggle("Hide file paths in new log entries", isOn: $options.redactPaths)
                Text("Existing entries stay unchanged. Hiding paths makes it harder to identify individual files later.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }.formStyle(.grouped).frame(width: 450, height: 500)
    }
}
