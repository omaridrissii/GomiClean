import SwiftUI
#if !WIDGET
import GomiCleanCore
#endif

/// Shared by the sandboxed widget and the optional desktop monitor.
struct StatusCard: View {
    let metrics: SystemMetrics
    let updated: Date?
    var compact = false

    private var accent: Color { Color(red: 0.28, green: 0.42, blue: 0.91) }
    private var mint: Color { Color(red: 0.04, green: 0.65, blue: 0.59) }

    private func bytes(_ value: Int64?) -> String {
        value?.formatted(.byteCount(style: .file, spellsOutZero: false)) ?? "—"
    }

    var body: some View {
        VStack(spacing: compact ? 7 : 12) {
            HStack(spacing: 5) {
                Image(systemName: "sparkles").foregroundStyle(accent).accessibilityHidden(true)
                Text("GomiClean").font(.system(.subheadline, design: .rounded).bold())
                Spacer(minLength: 0)
                if !compact, let updated {
                    Text(updated, style: .time).font(.caption).foregroundStyle(.secondary)
                        .accessibilityLabel("Updated \(updated.formatted(date: .omitted, time: .shortened))")
                }
            }
            if compact {
                VStack(alignment: .leading, spacing: 5) {
                    Text(bytes(metrics.diskAvailable)).font(.system(size: 26, weight: .semibold, design: .rounded))
                    Text("Free space").font(.caption).foregroundStyle(.secondary)
                    meter(metrics.diskAvailable, metrics.diskTotal, mint)
                    if let updated {
                        Text(updated, style: .time).font(.caption2).foregroundStyle(.secondary)
                            .accessibilityLabel("Updated \(updated.formatted(date: .omitted, time: .shortened))")
                    }
                }
            } else {
                HStack(spacing: 18) {
                    reading("Free space", "internaldrive", metrics.diskAvailable, metrics.diskTotal, mint)
                    reading("Memory used", "memorychip", metrics.memoryUsed, metrics.memoryTotal, accent)
                }
                HStack {
                    if let cpu = metrics.cpuPercent {
                        Label("CPU \(Int(cpu.rounded()))%", systemImage: "cpu")
                    } else {
                        Text("\(bytes(metrics.diskTotal)) capacity")
                    }
                    Spacer()
                    if let battery = metrics.batteryPercent {
                        Label("\(battery)%", systemImage: metrics.charging == true ? "bolt.fill" : "battery.75")
                            .accessibilityLabel("Battery \(battery) percent")
                    }
                }.foregroundStyle(.secondary).font(.caption)
            }
        }
        .lineLimit(1).minimumScaleFactor(0.75).monospacedDigit()
    }

    private func reading(_ title: String, _ symbol: String, _ amount: Int64?, _ total: Int64?, _ tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Label(title, systemImage: symbol).font(.caption).foregroundStyle(.secondary)
            Text(bytes(amount)).font(.system(size: 21, weight: .semibold, design: .rounded))
            meter(amount, total, tint)
        }.accessibilityElement(children: .combine)
    }

    private func meter(_ amount: Int64?, _ total: Int64?, _ tint: Color) -> some View {
        let fraction = min(1, max(0, Double(amount ?? 0) / Double(max(1, total ?? 1))))
        return GeometryReader { proxy in
            Capsule().fill(tint.opacity(0.16))
                .overlay(alignment: .leading) {
                    Capsule().fill(tint.gradient).frame(width: proxy.size.width * fraction)
                }
        }.frame(height: 5).accessibilityHidden(true)
    }
}
