import SwiftUI

/// Original vector illustration. Coordinates are in a 780 × 220 artboard.
struct Landscape: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let night = scheme == .dark
        Canvas { context, size in
            context.scaleBy(x: size.width / 780, y: size.height / 220)
            let rect = CGRect(x: 0, y: 0, width: 780, height: 220)
            func color(_ rgb: Int) -> Color {
                Color(red: Double(rgb >> 16) / 255, green: Double((rgb >> 8) & 255) / 255,
                      blue: Double(rgb & 255) / 255)
            }
            func gradient(_ top: Int, _ bottom: Int, _ start: CGFloat = 0) -> GraphicsContext.Shading {
                .linearGradient(Gradient(colors: [color(top), color(bottom)]),
                                startPoint: CGPoint(x: 0, y: start), endPoint: CGPoint(x: 0, y: 220))
            }
            func shape(_ points: [(CGFloat, CGFloat)], _ fill: GraphicsContext.Shading) {
                var path = Path()
                path.addLines(points.map { CGPoint(x: $0.0, y: $0.1) })
                path.closeSubpath()
                context.fill(path, with: fill)
            }
            context.fill(Path(rect), with: night ? gradient(0x1B2458, 0x9186DF) : gradient(0xA1CAFF, 0xF9FAFF))
            let sun = CGRect(x: 553, y: 37, width: 61, height: 61)
            context.fill(Path(ellipseIn: sun.insetBy(dx: -17, dy: -17)), with: .color(.white.opacity(0.13)))
            context.fill(Path(ellipseIn: sun), with: .color(color(night ? 0xE0E7FF : 0xFFF4C2)))
            for (x,y,w) in [(388,75,97), (698,54,104), (476,100,77), (610,81,62)] {
                let box = CGRect(x: x, y: y, width: w, height: 5)
                context.fill(Path(roundedRect: box, cornerRadius: 3), with: .color(.white.opacity(0.32)))
                context.fill(Path(roundedRect: box.offsetBy(dx: 30, dy: -6).insetBy(dx: 24, dy: -1),
                                  cornerRadius: 5), with: .color(.white.opacity(0.32)))
            }
            shape([(260,181),(401,115),(434,129),(488,97),(507,105),(522,95),(546,113),
                   (583,92),(650,118),(780,70),(780,220),(260,220)], gradient(0x9FB9FF, 0xD6E4FF, 90))
            shape([(288,200),(396,153),(421,131),(438,136),(464,113),(489,128),(518,107),
                   (558,135),(592,120),(635,86),(648,89),(678,56),(701,83),(712,80),
                   (732,102),(749,94),(780,108),(780,220),(288,220)], gradient(0x789DF0, 0xC5D8FF, 54))
            shape([(678,56),(701,83),(712,80),(732,102),(759,138),(698,113),(686,93)],
                  gradient(0x5979CF, 0x8BB7FE, 62))
            shape([(616,101),(635,86),(648,89),(678,56),(701,83),(712,80),(725,95),
                   (705,88),(700,95),(681,76),(673,94),(666,86),(646,108),(649,96),(639,91)],
                  .color(color(0xE7F0FF)))
            shape([(330,208),(414,172),(465,151),(497,157),(566,119),(601,137),(650,117),
                   (694,145),(758,117),(780,140),(780,220),(330,220)], gradient(0x7192E9,0xB9CCFF,120))
            shape([(415,194),(518,178),(610,151),(644,159),(732,128),(780,110),(780,220),(415,220)],
                  gradient(0x526BD2,0x94B2F9,111))
            shape([(320,200),(432,174),(469,179),(547,187),(642,205),(700,220),(303,220)],
                  gradient(0x7396F8,0x4666D3,174))
            shape([(475,220),(561,197),(607,188),(656,166),(690,166),(743,148),(780,143),(780,220)],
                  gradient(0x4661BD,0x253F9E,145))
            for i in 0..<62 {
                let x = 485 + CGFloat(i) * 5
                let h = CGFloat(8 + (i * 13) % 17) + CGFloat(i) / 3
                let y = 247 - CGFloat(i) * 1.49 + 3 * sin(CGFloat(i) * 0.52)
                for j in 0..<3 {
                    let top = y - h + CGFloat(j) * h * 0.24
                    let r = h * (0.13 + CGFloat(j) * 0.046)
                    shape([(x,top),(x-r,top+h*0.55),(x+r,top+h*0.55)], .color(color(0x233F98)))
                }
            }
            shape([(527,220),(661,189),(735,162),(780,151),(780,220)], .color(color(0x233F98)))
            for (x, y, w): (CGFloat, CGFloat, CGFloat) in [(506,52,10),(531,39,7),(472,44,6)] {
                var bird = Path()
                bird.move(to: CGPoint(x: x-w,y: y-4))
                bird.addQuadCurve(to: CGPoint(x: x,y: y), control: CGPoint(x:x-4, y:y-4))
                bird.addQuadCurve(to: CGPoint(x: x+w,y: y-6), control: CGPoint(x:x+3, y:y-6))
                context.stroke(bird, with: .color(night ? .white : color(0x4365AB)), lineWidth: 1.7)
            }
            if night { context.fill(Path(rect), with: .color(color(0x091343).opacity(0.36))) }
            let haze = color(night ? 0x222849 : 0xE7EFFF)
            context.fill(Path(rect), with: .linearGradient(
                Gradient(stops: [.init(color: haze, location: 0), .init(color: haze.opacity(0.96), location: 0.30),
                                 .init(color: haze.opacity(0.75), location: 0.45), .init(color: haze.opacity(0), location: 0.73)]),
                startPoint: .zero, endPoint: CGPoint(x: 780, y: 0)))
        }
    }
}
