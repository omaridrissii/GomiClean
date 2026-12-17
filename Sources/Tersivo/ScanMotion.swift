import SwiftUI
import TersivoCore

extension ScanStage {
    var title: String {
        switch self {
        case .caches: "Cache delle app e di sistema"
        case .logs: "Registri delle applicazioni"
        case .temporary: "File temporanei"
        case .large: "File grandi in Download"
        case .orphans: "Possibili residui delle app"
        case .performance: "Memoria e prestazioni"
        }
    }

    var symbol: String {
        switch self {
        case .caches: "square.3.layers.3d"
        case .logs: "doc.text"
        case .temporary: "clock"
        case .large: "folder"
        case .orphans: "puzzlepiece.extension"
        case .performance: "waveform.path.ecg"
        }
    }
}

/// Isolate the animated value from list layout and file enumeration.
struct ByteCounter: View {
    let bytes: Int64
    var live = false
    @State private var displayed: Double = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if live {
                // Progress events already give us a rising count. Format once
                // per real update instead of inventing intermediate readings.
                Text(sizeText(bytes))
            } else {
                InterpolatedBytes(value: reduceMotion ? Double(bytes) : displayed)
                    .onChange(of: bytes, initial: true) {
                        let duration = displayed == 0 ? 0.6 : 0.24
                        withAnimation(reduceMotion ? nil : .easeOut(duration: duration)) {
                            displayed = Double(bytes)
                        }
                    }
            }
        }
            .monospacedDigit().lineLimit(1).minimumScaleFactor(0.65)
            .accessibilityLabel(sizeText(bytes))
    }
}

private struct InterpolatedBytes: View, Animatable {
    var value: Double
    nonisolated var animatableData: Double {
        get { value }
        set { value = newValue }
    }
    var body: some View {
        let n = max(value, 0)
        let unit: (Double, String) = n >= 1e12 ? (1e12, "TB") :
            n >= 1e9 ? (1e9, "GB") : n >= 1e6 ? (1e6, "MB") : n >= 1e3 ? (1e3, "kB") : (1, "B")
        let format = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(0...(unit.0 > 1 ? 2 : 0)))
        Text("\((n / unit.0).formatted(format)) \(unit.1)")
    }
}

struct ProgressScene: View {
    let store: Store
    let cleaning: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var phase

    var body: some View {
        let event = store.scanProgress
        let live = phase == .active && !reduceMotion
        let index = event.stage.rawValue
        let fraction = cleaning ? Double(store.processed) / Double(max(1, store.requested))
                                : Double(index) / Double(ScanStage.allCases.count)
        VStack(spacing: 0) {
            Spacer()
            Radar(fraction: fraction, icon: cleaning ? "trash" : event.stage.symbol, live: live)
            Text(cleaning ? "Pulizia in corso" : event.stage.title)
                .font(.system(size: 26, weight: .semibold))
                .id(cleaning ? -1 : index)
                .transition(.opacity.combined(with: .offset(y: live ? 6 : 0)))
                .animation(live ? .easeOut(duration: 0.18) : nil, value: index)
                .padding(.top, 22)
            Text(cleaning ? "\(store.processed.formatted()) di \(store.requested.formatted()) elementi verificati"
                 : "Fase \(index + 1) di \(ScanStage.allCases.count)   ·   \(event.visited.formatted()) elementi esaminati")
                .font(.system(size: 14)).foregroundStyle(.secondary).padding(.top, 9)
            ByteCounter(bytes: cleaning ? store.movedBytes : event.bytes, live: true)
                .font(.system(size: 36, weight: .bold, design: .rounded)).padding(.top, 38)
            Text(cleaning ? "Spostati nel Cestino" : "Spazio individuato")
                .foregroundStyle(.secondary).padding(.top, 3)
            Group {
                if !cleaning {
                    Button("Annulla scansione") { store.cancel() }
                        .keyboardShortcut(.cancelAction).controlSize(.large)
                } else {
                    Text("Lo spazio si libera quando svuoti il Cestino.").foregroundStyle(.secondary)
                }
            }.frame(height: 40).padding(.top, 34)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(RadialGradient(colors: [Color.iris.opacity(0.11), .clear], center: UnitPoint(x: 0.5, y: 0.32),
                                   startRadius: 18, endRadius: 340))
    }
}

private struct Radar: View {
    let fraction: Double
    let icon: String
    let live: Bool
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let accent = scheme == .dark ? Color(hex: 0xA8B5FF) : Color.iris
        ZStack {
            Circle().fill(accent.opacity(0.065))
            Circle().stroke(accent.opacity(0.18), lineWidth: 1)
            Circle().stroke(accent.opacity(0.28), style: StrokeStyle(lineWidth: 6, dash: [1, 4.65])).padding(9)
            Circle().stroke(accent.opacity(0.13), lineWidth: 7).padding(25)
            Sweep(accent: accent, fraction: fraction, live: live)
                .frame(width: 226, height: 226).allowsHitTesting(false)
            Circle().fill(scheme == .dark ? Color(hex: 0x292B41) : .white).padding(45)
                .shadow(color: accent.opacity(0.18), radius: 14, y: 6)
            Image(systemName: icon).font(.system(size: 42, weight: .medium)).foregroundStyle(accent.gradient)
                .contentTransition(live ? .symbolEffect(.replace) : .identity)
        }.frame(width: 226, height: 226).accessibilityHidden(true)
    }
}

/// The two arcs are composited independently from the SwiftUI text and icon.
/// Only stage changes and progress reports update their target values.
private struct Sweep: NSViewRepresentable {
    let accent: Color
    let fraction: Double
    let live: Bool

    final class Coordinator {
        let sweep = CAGradientLayer()
        let arc = CAShapeLayer()
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSView {
        let view = NSView(frame: NSRect(x: 0, y: 0, width: 226, height: 226))
        view.wantsLayer = true
        let layer = context.coordinator.sweep
        layer.frame = view.bounds
        layer.type = .conic
        layer.startPoint = CGPoint(x: 0.5, y: 0.5)
        layer.endPoint = CGPoint(x: 0.5, y: 1)
        let ring = CAShapeLayer()
        ring.frame = view.bounds
        ring.path = CGPath(ellipseIn: view.bounds.insetBy(dx: 2, dy: 2), transform: nil)
        ring.strokeColor = NSColor.white.cgColor
        ring.lineWidth = 3.5
        ring.fillColor = nil
        layer.mask = ring
        layer.locations = [0, 0.70, 1]
        view.layer?.addSublayer(layer)
        let arc = context.coordinator.arc
        arc.frame = view.bounds
        let path = CGMutablePath()
        path.addArc(center: CGPoint(x: 113, y: 113), radius: 88,
                    startAngle: .pi / 2, endAngle: -1.5 * .pi, clockwise: true)
        arc.path = path
        arc.lineWidth = 7
        arc.fillColor = nil
        arc.lineCap = .round
        arc.strokeEnd = fraction
        view.layer?.addSublayer(arc)
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        let layer = context.coordinator.sweep
        let arc = context.coordinator.arc
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let color = NSColor(accent)
        arc.strokeColor = color.cgColor
        layer.colors = [color.withAlphaComponent(0).cgColor, color.withAlphaComponent(0).cgColor, color.cgColor]
        layer.isHidden = !live
        if !live {
            layer.removeAllAnimations()
            arc.removeAllAnimations()
        } else if layer.animation(forKey: "sweep") == nil {
            let spin = CABasicAnimation(keyPath: "transform.rotation.z")
            spin.fromValue = 0
            spin.toValue = -2 * Double.pi
            spin.duration = 2.4
            spin.repeatCount = .infinity
            layer.add(spin, forKey: "sweep")
        }
        guard arc.strokeEnd != fraction else { return }
        if live {
            let fill = CABasicAnimation(keyPath: "strokeEnd")
            fill.fromValue = arc.presentation()?.strokeEnd ?? arc.strokeEnd
            fill.toValue = fraction
            fill.duration = 0.22
            fill.timingFunction = CAMediaTimingFunction(name: .easeOut)
            arc.add(fill, forKey: "fill")
        }
        arc.strokeEnd = fraction
    }

    static func dismantleNSView(_ view: NSView, coordinator: Coordinator) {
        coordinator.sweep.removeAllAnimations()
        coordinator.arc.removeAllAnimations()
    }
}

struct Completion: View {
    let store: Store
    let receipt: Receipt
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false

    var body: some View {
        let complete = receipt.errors.isEmpty && receipt.moved == receipt.requested
        let accent = complete ? Color.lagoon : Color.orange
        VStack(spacing: 12) {
            Spacer()
            ZStack {
                Circle().fill(accent.opacity(0.07))
                Circle().fill(accent.opacity(0.12)).padding(17)
                Image(systemName: complete ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                    .font(.system(size: 90)).foregroundStyle(.white, accent.gradient)
            }.frame(width: 164, height: 164)
                .scaleEffect(appeared || reduceMotion ? 1 : 0.76)
                .onAppear { withAnimation(.spring(duration: 0.52, bounce: 0.36)) { appeared = true } }
            Text(complete ? "Mac pulito!" : "Controlla il risultato")
                .font(.system(size: 30, weight: .bold)).padding(.bottom, 10)
            ByteCounter(bytes: receipt.movedBytes).font(.system(size: 44, weight: .bold, design: .rounded))
            Text("Nel Cestino \(receipt.moved.formatted()) di \(receipt.requested.formatted()) elementi")
                .font(.headline)
            Text("Lo spazio sarà disponibile dopo lo svuotamento del Cestino.")
                .foregroundStyle(.secondary)
            if let error = receipt.errors.first {
                Text(error).font(.callout).lineLimit(2).foregroundStyle(.orange).help(error)
            }
            HStack(spacing: 22) {
                Button("Apri registro") { store.show(.history) }.buttonStyle(.link)
                Button("Fine") { store.resetScan() }.buttonStyle(ActionStyle(compact: true))
            }.padding(.top, 24)
            Spacer()
        }
        .multilineTextAlignment(.center).padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(RadialGradient(colors: [accent.opacity(0.09), .clear], center: UnitPoint(x: 0.5, y: 0.3),
                                   startRadius: 5, endRadius: 370))
    }
}
