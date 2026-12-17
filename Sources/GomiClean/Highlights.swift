import SwiftUI
import GomiCleanCore

struct ScanHighlights: View {
    let store: Store
    let plan: SmartPlan
    @State private var detail: Set<Kind>?
    @State private var performance = false
    @Environment(\.accessibilityReduceMotion) private var reduced

    var body: some View {
        Group {
            if let detail {
                Summary(store: store, plan: plan, back: { self.detail = nil }, expanded: detail)
            } else {
                cards
            }
        }
        .animation(reduced ? nil : .easeInOut(duration: 0.18), value: detail)
    }

    private var cards: some View {
        let cleanup: Set<Kind> = [.cache, .temporary, .systemCache, .log]
        let bytes = plan.groups.filter { cleanup.contains($0.id) }.reduce(Int64.zero) { $0 + $1.bytes }
        let issues = plan.report.review.issues.count
        let metrics = plan.report.metrics
        let large = plan.groups.first { $0.id == .large }
        let preferences = plan.groups.first { $0.id == .orphan }
        return VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Scan highlights").font(.system(size: 28, weight: .bold))
                Spacer()
                Button { store.scan() } label: { Label("Rescan", systemImage: "arrow.clockwise") }
                Button { store.resetScan() } label: { Image(systemName: "xmark") }.accessibilityLabel("Close results")
            }
            Text(issues > 0 ? "Partial scan · Review the skipped locations before cleaning." :
                    "Explore the results, then review your selection before moving files to Trash.")
                .foregroundStyle(.secondary)
            HStack(spacing: 14) {
                card("Cleanup", "sparkles", .lagoon, sizeText(bytes), "Caches, logs and temp files", "Review") { detail = cleanup }
                card("Scan coverage", "checkmark.shield.fill", issues == 0 ? .iris : .orange,
                     issues == 0 ? "Complete" : "Partial", issues == 0 ? "No reported scan issues" : "\(issues) reported issues",
                     issues == 0 ? "Permissions" : "View details") {
                    if issues == 0 { store.show(.access) } else { coverage = true }
                }
                card("Performance", "bolt.fill", .orange, metrics.cpuPercent.map { "\(Int($0.rounded()))% CPU" } ?? "Mac status",
                     "\(sizeText(metrics.memoryUsed)) memory used", "View snapshot") { performance = true }
            }
            HStack(spacing: 14) {
                card("App leftovers", "square.stack.3d.up.fill", .orchid,
                     sizeText(preferences?.bytes), "Possible preferences · \(preferences?.items.count ?? 0)", "Review") { detail = [.orphan] }
                card("Large downloads", "folder.fill", .blue, sizeText(large?.bytes),
                     "500 MB or larger · \(large?.items.count ?? 0)", "Review") { detail = [.large] }
            }
            HStack {
                Button { store.show(.space) } label: { Label("Explore Space Map", systemImage: "circle.hexagongrid") }
                    .buttonStyle(.link)
                Spacer()
                Text("\(sizeText(plan.selectedBytes)) selected").font(.headline).monospacedDigit()
                Button("Review All") { detail = [] }.buttonStyle(ActionStyle(compact: true))
            }.padding(.top, 6)
        }.padding(32).padding(.top, 12)
        .sheet(isPresented: $performance) {
            VStack(spacing: 20) {
                Text("At scan time").font(.headline)
                StatusCard(metrics: metrics, updated: plan.report.review.date)
                Button("Done") { performance = false }.keyboardShortcut(.defaultAction)
            }.padding(26).frame(width: 364)
        }
        .sheet(isPresented: $coverage) {
            VStack(alignment: .leading) {
                Text("Partial scan").font(.title2.bold())
                List(plan.report.review.issues.indices, id: \.self) { Text(plan.report.review.issues[$0]).textSelection(.enabled) }
                Button("Done") { coverage = false }.keyboardShortcut(.defaultAction)
            }.padding(24).frame(width: 540, height: 360)
        }
    }

    @State private var coverage = false

    private func card(_ title: String, _ symbol: String, _ color: Color, _ value: String,
                      _ note: String, _ action: String, perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            VStack(alignment: .leading, spacing: 6) {
                Text(title).font(.headline)
                Spacer(minLength: 25)
                Text(value).font(.system(size: 26, weight: .bold, design: .rounded)).lineLimit(1).minimumScaleFactor(0.7)
                Text(note).font(.callout).foregroundStyle(.secondary).lineLimit(2)
                Spacer(minLength: 8)
                Label(action, systemImage: "arrow.up.right").font(.subheadline.bold())
            }
            .padding(18).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background(alignment: .topTrailing) {
                Image(systemName: symbol).font(.system(size: 65, weight: .semibold)).foregroundStyle(color.gradient)
                    .rotationEffect(.degrees(-12)).offset(x: 9, y: 13).opacity(0.48).accessibilityHidden(true)
            }
            .background(RadialGradient(colors: [color.opacity(0.28), color.opacity(0.035)], center: .topTrailing,
                                       startRadius: 0, endRadius: 225))
            .clipShape(RoundedRectangle(cornerRadius: 18)).surface(18)
            .contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}
