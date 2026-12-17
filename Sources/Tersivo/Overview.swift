import SwiftUI
import TersivoCore

struct Overview: View {
    let store: Store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            switch store.phase {
            case .ready: Dashboard(store: store)
            case .scanning, .cleaning: ProgressScene(store: store, cleaning: store.phase == .cleaning)
            case .summary:
                if let plan = store.plan { Summary(store: store, plan: plan) }
            case .finished:
                if let receipt = store.receipt { Completion(store: store, receipt: receipt) }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .id(store.phase)
        .transition(reduceMotion ? .identity : .opacity)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(reduceMotion ? nil : .spring(duration: 0.38, bounce: 0.07), value: store.phase)
    }
}

private struct Dashboard: View {
    let store: Store
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(spacing: 0) {
            GeometryReader { proxy in
                Landscape()
                VStack(spacing: 0) {
                    Text("Scansione intelligente")
                        .font(.system(size: 36, weight: .bold)).tracking(-0.9)
                        .accessibilityAddTraits(.isHeader)
                    Text("Trova lo spazio recuperabile e controlla le prestazioni del Mac.")
                        .font(.system(size: 15)).foregroundStyle(.primary.opacity(0.75))
                        .padding(.top, 10)
                    Button { store.scan() } label: {
                        Label("Avvia scansione", systemImage: "sparkles")
                    }
                    .buttonStyle(ActionStyle()).padding(.top, 26)
                    .help("Analizza cache, log, file temporanei, Download, preferenze e risorse")
                }
                .foregroundStyle(scheme == .dark ? .white : Color(hex: 0x182749))
                .position(x: proxy.size.width * 0.5, y: proxy.size.height * 0.355)
            }
            .clipped()
            ResourceStrip(store: store).frame(height: 232)
        }
    }
}

private struct ResourceStrip: View {
    let store: Store
    @Environment(\.scenePhase) private var phase

    var body: some View {
        let m = store.metrics
        VStack(spacing: 18) {
            HStack(spacing: 9) {
                Text("Stato del Mac").font(.system(size: 19, weight: .semibold))
                Circle().fill(phase == .active ? Color.lagoon : .secondary.opacity(0.5)).frame(width: 7, height: 7)
                    .help(phase == .active ? "Aggiornamento attivo" : "Aggiornamento in pausa")
                Spacer()
                if let battery = m.batteryPercent {
                    Label("\(battery)%", systemImage: m.charging == true
                          ? "battery.100.bolt" : "battery.\(Int((Double(battery) / 25).rounded()) * 25)")
                        .font(.system(size: 13, weight: .medium)).foregroundStyle(.secondary)
                        .help(m.charging == true ? "In carica" : "Livello della batteria")
                }
            }
            HStack(spacing: 14) {
                GaugeCard(title: "CPU in uso", symbol: "cpu", tint: .iris,
                          reading: m.cpuPercent.map { "\(Int($0.rounded()))%" } ?? "—",
                          fraction: (m.cpuPercent ?? 0) / 100)
                GaugeCard(title: "Memoria in uso", symbol: "memorychip", tint: .orchid,
                          reading: sizeText(m.memoryUsed),
                          fraction: Double(m.memoryUsed ?? 0) / Double(max(1, m.memoryTotal ?? 1)))
                    .help("RAM fisica stimata su \(sizeText(m.memoryTotal))")
                GaugeCard(title: "Disco libero", symbol: "internaldrive", tint: .lagoon,
                          reading: sizeText(m.diskAvailable),
                          fraction: Double(m.diskAvailable ?? 0) / Double(max(1, m.diskTotal ?? 1)))
                    .help("Disponibile sul volume da \(sizeText(m.diskTotal))")
            }
        }
        .padding(.horizontal, 32)
        .task(id: phase) {
            guard phase == .active else { return }
            let sampler = MetricsSampler()
            while !Task.isCancelled {
                let metrics = await sampler.sample()
                guard !Task.isCancelled, store.phase == .ready else { return }
                store.metrics = metrics
                try? await Task.sleep(for: metrics.cpuPercent == nil ? .seconds(1) : .seconds(3),
                                      tolerance: .milliseconds(300))
            }
        }
    }
}

private struct GaugeCard: View {
    let title: String
    let symbol: String
    let tint: Color
    let reading: String
    let fraction: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 16) {
            ZStack {
                Circle().stroke(tint.opacity(0.14), lineWidth: 5)
                Circle().trim(from: 0, to: max(0, min(1, fraction)))
                    .stroke(tint.gradient, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(reduceMotion ? nil : .easeInOut(duration: 0.4), value: fraction)
                Image(systemName: symbol).font(.system(size: 19, weight: .medium)).foregroundStyle(tint)
            }.frame(width: 50, height: 50)
            VStack(alignment: .leading, spacing: 5) {
                Text(title).font(.system(size: 13, weight: .medium)).foregroundStyle(.secondary)
                Text(reading).font(.system(size: 25, weight: .semibold, design: .rounded)).monospacedDigit()
                    .contentTransition(reduceMotion ? .identity : .numericText())
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.24), value: reading)
            }
            .lineLimit(1).minimumScaleFactor(0.72)
        }
        .padding(.horizontal, 21).frame(maxWidth: .infinity, minHeight: 106, alignment: .leading)
        .surface(18).accessibilityElement(children: .combine)
    }
}

struct ActionStyle: ButtonStyle {
    var compact = false
    @State private var hovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        let highlighted = hovered && enabled
        configuration.label
            .font(.system(size: compact ? 15 : 17, weight: .semibold))
            .foregroundStyle(.white).padding(.horizontal, compact ? 24 : 30)
            .frame(height: compact ? 44 : 54)
            .background(LinearGradient(colors: [Color(hex: 0x546CFC), Color(hex: 0x423ACD)],
                                       startPoint: .topLeading, endPoint: .bottomTrailing), in: Capsule())
            .overlay(Capsule().strokeBorder(.white.opacity(0.21), lineWidth: 0.7))
            .shadow(color: Color.iris.opacity(highlighted ? 0.36 : 0.22), radius: highlighted ? 13 : 8, y: 5)
            .brightness(configuration.isPressed ? -0.07 : (highlighted ? 0.045 : 0))
            .scaleEffect(reduceMotion ? 1 : (configuration.isPressed ? 0.965 : (highlighted ? 1.025 : 1)))
            .opacity(enabled ? 1 : 0.42)
            .contentShape(Capsule())
            .onHover { hovered = $0 }
            .animation(.easeOut(duration: 0.16), value: highlighted)
            .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
    }
}
