import SwiftUI
import TersivoCore

struct Overview: View {
    let store: Store
    @Environment(\.scenePhase) private var phase
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            banner.frame(minHeight: 184, maxHeight: 265)
            HStack(spacing: 7) {
                Text("Risorse").font(.system(size: 18, weight: .semibold))
                Spacer()
                Circle().fill(Color.lagoon).frame(width: 7, height: 7)
                Text("In tempo reale").font(.system(size: 12)).foregroundStyle(.secondary)
            }
            .padding(.top, 25).padding(.bottom, 13)
            resources
            Text("Accesso rapido").font(.system(size: 18, weight: .semibold))
                .padding(.top, 25).padding(.bottom, 13)
            HStack(spacing: 14) {
                shortcut(.apps, "Disinstalla app e residui", .iris)
                shortcut(.large, "Esplora una cartella", .lagoon)
            }
            Spacer(minLength: 0)
        }
        .task(id: phase) {
            guard phase == .active else { return }
            let sampler = MetricsSampler()
            while !Task.isCancelled {
                let metrics = await sampler.sample()
                guard !Task.isCancelled else { return }
                store.metrics = metrics
                try? await Task.sleep(for: metrics.cpuPercent == nil ? .seconds(1) : .seconds(3),
                                      tolerance: .milliseconds(300))
            }
        }
    }

    private var banner: some View {
        ZStack(alignment: .leading) {
            Landscape()
            VStack(alignment: .leading, spacing: 10) {
                if let clean = store.clean {
                    Text("Spazio liberabile stimato").font(.headline).foregroundStyle(.secondary)
                    Text(sizeText(clean.bytes)).font(.system(size: 34, weight: .bold, design: .rounded))
                    Text(clean.issues.isEmpty ? "Cache e log da esaminare" : "Scansione parziale • Controlla gli avvisi")
                        .foregroundStyle(.secondary)
                } else {
                    Text("Pulizia intelligente").font(.system(size: 26, weight: .bold))
                    Text("Trova cache e log meno recenti.\nScegli cosa spostare nel Cestino.")
                        .font(.system(size: 14)).lineSpacing(4).foregroundStyle(.primary.opacity(0.7))
                }
                Button {
                    if store.clean == nil { store.scan() } else { store.show(.clean) }
                } label: {
                    Label(store.clean == nil ? "Avvia scansione" : "Vedi risultati", systemImage: "sparkles")
                        .font(.system(size: 14, weight: .semibold)).padding(.horizontal, 18)
                        .frame(height: 39).foregroundStyle(.white)
                        .background(Color.iris.gradient, in: Capsule())
                        .shadow(color: Color.iris.opacity(0.22), radius: 5, y: 3)
                }.buttonStyle(.plain).padding(.top, 10)
            }
            .foregroundStyle(scheme == .dark ? Color.white : Color(red: 0.09, green: 0.14, blue: 0.29))
            .padding(.leading, 29)
        }
        .clipShape(RoundedRectangle(cornerRadius: 20))
        .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(Color.iris.opacity(0.10)))
    }

    private var resources: some View {
        let m = store.metrics
        return HStack(spacing: 14) {
            meter("CPU", "cpu", .iris, m.cpuPercent.map { "\(Int($0.rounded()))%" } ?? "—",
                  "in uso", (m.cpuPercent ?? 0) / 100)
            meter("Memoria", "memorychip", .orchid, sizeText(m.memoryUsed),
                  "di \(sizeText(m.memoryTotal))", Double(m.memoryUsed ?? 0) / Double(max(1, m.memoryTotal ?? 1)))
            meter("Disco", "internaldrive", .lagoon, sizeText(m.diskAvailable),
                  "liberi", Double(m.diskAvailable ?? 0) / Double(max(1, m.diskTotal ?? 1)))
                .help("Spazio disponibile su \(sizeText(m.diskTotal)) totali")
        }
    }

    private func meter(_ title: String, _ symbol: String, _ color: Color, _ value: String,
                       _ subtitle: String, _ fraction: Double) -> some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack(spacing: 9) {
                SymbolTile(name: symbol, tint: color, side: 32)
                Text(title).font(.system(size: 14, weight: .medium))
            }
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(value).font(.system(size: 24, weight: .semibold, design: .rounded)).monospacedDigit()
                Text(subtitle).font(.system(size: 12)).foregroundStyle(.secondary)
            }
            .lineLimit(1).minimumScaleFactor(0.75)
            GeometryReader { proxy in
                Capsule().fill(color.opacity(0.13))
                    .overlay(alignment: .leading) {
                        Capsule().fill(color.gradient)
                            .frame(width: proxy.size.width * min(1, max(0, fraction)))
                            .animation(reduceMotion ? nil : .easeInOut(duration: 0.35), value: fraction)
                    }
            }.frame(height: 6)
        }.padding(18).frame(maxWidth: .infinity, alignment: .leading).surface()
            .accessibilityElement(children: .combine)
    }

    private func shortcut(_ page: Page, _ detail: String, _ color: Color) -> some View {
        Button { store.show(page) } label: {
            HStack(spacing: 13) {
                SymbolTile(name: page.symbol, tint: color, side: 42)
                VStack(alignment: .leading, spacing: 4) {
                    Text(page.rawValue).font(.system(size: 15, weight: .semibold))
                    Text(detail).font(.system(size: 13)).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(.tertiary).fontWeight(.semibold)
            }.padding(18).surface().contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}
