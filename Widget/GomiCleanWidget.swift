import SwiftUI
import WidgetKit

private struct Reading: TimelineEntry {
    let date = Date()
    let metrics: SystemMetrics
}

private struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> Reading {
        Reading(metrics: SystemMetrics(memoryUsed: 8_500_000_000, memoryTotal: 16_000_000_000,
                                      diskAvailable: 165_000_000_000, diskTotal: 500_000_000_000))
    }

    func getSnapshot(in context: Context, completion: @escaping (Reading) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : Reading(metrics: MetricsSampler.snapshot()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<Reading>) -> Void) {
        let reading = Reading(metrics: MetricsSampler.snapshot())
        completion(Timeline(entries: [reading], policy: .after(reading.date.addingTimeInterval(30 * 60))))
    }
}

private struct WidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: Reading

    var body: some View {
        StatusCard(metrics: entry.metrics, updated: entry.date, compact: family == .systemSmall)
            .containerBackground(for: .widget) {
                LinearGradient(colors: [.blue.opacity(0.14), .clear, .mint.opacity(0.10)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
            }
    }
}

@main
struct GomiCleanWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "GomiCleanStatus", provider: Provider()) { WidgetView(entry: $0) }
            .configurationDisplayName("Mac Status")
            .description("Check free disk space or add estimated memory use. Click to open GomiClean.")
            .supportedFamilies([.systemSmall, .systemMedium])
    }
}
