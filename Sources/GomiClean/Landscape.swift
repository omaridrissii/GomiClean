import SwiftUI

/// A still alpine lake. Only the foreground scan controls animate.
struct Landscape: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let night = scheme == .dark
        Canvas { context, size in
            context.scaleBy(x: size.width / 860, y: size.height / 500)
            func tint(_ light: Int, _ dark: Int) -> Color { Color(hex: night ? dark : light) }
            func gradient(_ colors: [Color], from: CGFloat, to: CGFloat) -> GraphicsContext.Shading {
                .linearGradient(Gradient(colors: colors), startPoint: CGPoint(x: 0, y: from),
                                endPoint: CGPoint(x: 0, y: to))
            }
            func shape(_ points: [(CGFloat, CGFloat)], _ fill: GraphicsContext.Shading) {
                var path = Path()
                path.addLines(points.map { CGPoint(x: $0.0, y: $0.1) })
                path.closeSubpath()
                context.fill(path, with: fill)
            }
            func glint(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ color: Color) {
                context.fill(Path(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerRadius: h / 2),
                             with: .color(color))
            }
            let sky = [tint(0xBCD9FF, 0x141C42), tint(0xE2EFFF, 0x283D72),
                       tint(0xFFF0E1, 0x9285B1)]
            context.fill(Path(CGRect(x: 0, y: 0, width: 860, height: 500)), with: gradient(sky, from: -36, to: 378))
            let light = tint(0xFFFFFF, 0x9EAEFF).opacity(night ? 0.08 : 0.55)
            context.fill(Path(CGRect(x: 0, y: 0, width: 860, height: 384)), with: .radialGradient(
                Gradient(colors: [light, light.opacity(0)]), center: CGPoint(x: 430, y: 110), startRadius: 60, endRadius: 420))
            let sun = CGRect(x: 678, y: 201, width: 75, height: 75)
            for inset: CGFloat in [54, 25, 10, 0] {
                context.fill(Path(ellipseIn: sun.insetBy(dx: -inset, dy: -inset)),
                             with: .color(tint(0xFFF6D6,0xF5F5FF).opacity(inset == 0 ? 1 : (night ? 0.055 : 0.20))))
            }
            if night {
                for i in 1...47 {
                    let x = CGFloat(i * 181 % 850)
                    let y = CGFloat(i * 53 % 210)
                    guard x < 264 || x > 610 else { continue }
                    glint(x, y, 2, 2, .white.opacity(i % 3 == 0 ? 0.65 : 0.32))
                }
            }
            for (x,y,w): (CGFloat,CGFloat,CGFloat) in [(25,171,105),(103,197,97),(625,256,89),(777,135,102)] {
                let cloud = Color.white.opacity(night ? 0.09 : 0.47)
                glint(x,y,w,4,cloud)
                glint(x+18,y-6,w*0.52,6,cloud)
            }

            // Snow ridges and foothills in successively deeper shades.
            let snow = tint(0xFBFBFF, 0xB4C0E7)
            shape([(0,243),(130,269),(215,255),(272,299),(302,290),(363,324),(421,306),(464,326),
                   (536,288),(566,301),(632,260),(692,301),(803,270),(860,298),(860,410),(0,410)],
                  gradient([tint(0xABBFF0,0x7682B0),tint(0xF4E6F3,0xBA9CBC)],from: 250,to: 374))
            shape([(0,269),(51,237),(84,255),(133,201),(188,267),(199,259),(252,308),
                   (276,300),(342,338),(412,370),(0,395)],
                  gradient([tint(0x80A7ED,0x556BA1),tint(0xD5DFF9,0xA194B7)],from: 215,to: 379))
            shape([(133,201),(131,253),(107,286),(31,338),(0,311),(41,269),(87,251)],
                  .color(tint(0x7197E1,0x435A90)))
            shape([(60,261),(85,253),(133,201),(188,267),(199,259),(230,289),(194,273),
                   (183,285),(156,249),(151,257),(132,225),(117,253),(110,245),(89,269)],
                  .color(snow))
            shape([(860,197),(822,230),(809,225),(754,289),(714,272),(653,318),(628,311),(566,345),
                   (475,376),(860,399)], gradient([tint(0x80A2E6,0x455A96),tint(0xCFDAF9,0x9092BF)],from: 206,to: 371))
            shape([(860,197),(822,230),(809,225),(767,274),(807,242),(823,254),(828,236),(850,224),(860,231)],
                  .color(snow))
            shape([(0,270),(79,295),(120,287),(184,320),(208,317),(306,352),(365,356),
                   (452,390),(0,400)], gradient([tint(0x658BDA,0x344981),tint(0xBCDAFF,0x717BB8)],from: 270,to: 390))
            shape([(860,269),(804,292),(758,325),(737,314),(693,337),(628,343),(541,376),
                   (481,382),(440,395),(860,395)], gradient([tint(0x648BDD,0x394F85),tint(0x9ABAF6,0x7373AA)],from: 264,to: 395))
            shape([(0,306),(67,315),(149,359),(211,357),(286,381),(343,382),(383,396),(0,396)],
                  .color(tint(0x5377CE,0x2F4179)))
            shape([(860,307),(761,338),(710,354),(666,354),(541,396),(860,396)],
                  .color(tint(0x4F76C6,0x34477B)))

            // Water, broken reflections and two small sails.
            shape([(0,393),(860,393),(860,500),(0,500)],gradient([tint(0xCCE6FF,0x788BC3),
                   tint(0x8ABAF5,0x334E8B),tint(0x719EEB,0x233666)],from: 393,to: 500))
            shape([(0,394),(372,394),(302,406),(353,413),(205,422),(0,460)],
                  .color(tint(0x4467C9,0x253672).opacity(0.24)))
            shape([(860,394),(559,394),(616,410),(587,416),(860,451)],
                  .color(tint(0x4467C9,0x253672).opacity(0.24)))
            for i in 0..<62 {
                let x = CGFloat(i * 137 % 790)
                let y = 397 + CGFloat(i * 31 % 94)
                glint(x,y,CGFloat(i * 17 % 65 + 10),1.6,.white.opacity((i % 3 == 1) ? 0.31 : 0.16))
            }
            shape([(465,410),(480,380),(480,410)],.color(.white))
            shape([(483,388),(492,409),(483,409)],.color(tint(0xFFF4DC,0xCDD3F5)))
            shape([(462,413),(495,413),(489,418),(467,418)],.color(tint(0x304B93,0x12244F)))
            glint(467,420,32,1.8,.white.opacity(0.7))
            glint(475,424,15,2,.white.opacity(0.42))

            // A single path per bank keeps the forest inexpensive to draw.
            for bank in 0...1 {
                let count = bank == 0 ? 46 : 36
                var trees = Path()
                for i in 0..<count {
                    let t = CGFloat(i) / CGFloat(count)
                    let x = (bank == 0 ? 284 * t : 860 - 228 * t) + 1.8 * sin(CGFloat(i) * 2.8)
                    let y = 421 - pow(1 - t, 1.4) * CGFloat(bank == 0 ? 46 : 36)
                    let h = (CGFloat((i * 43 + i * i * 7) % 31) + 23) * (1.42 - t)
                    let r = h * 0.24
                    for j in 0...2 {
                        let k = CGFloat(j) * 0.245
                        let half = r * (1 - 0.86 * k)
                        trees.move(to: CGPoint(x: x, y: y - (k + 0.51) * h))
                        trees.addLine(to: CGPoint(x: x + half, y: y - k * h))
                        trees.addLine(to: CGPoint(x: x - half, y: y - k * h))
                        trees.closeSubpath()
                    }
                }
                let ink = tint(0x3455AC,0x192956)
                context.fill(trees,with:.color(ink))
                if bank == 0 {
                    shape([(0,371),(68,381),(140,401),(286,415),(300,425),(0,437)],.color(ink))
                } else {
                    shape([(860,380),(759,399),(641,418),(622,425),(860,445)],.color(ink))
                }
            }
            for (x,y,w): (CGFloat,CGFloat,CGFloat) in [(146,106,12),(176,127,8),(114,131,6)] {
                var bird = Path()
                bird.move(to: CGPoint(x: x-w,y: y-4))
                bird.addQuadCurve(to: CGPoint(x: x,y: y), control: CGPoint(x:x-4, y:y-4))
                bird.addQuadCurve(to: CGPoint(x: x+w,y: y-6), control: CGPoint(x:x+3, y:y-6))
                context.stroke(bird, with: .color(tint(0x5376B9,0xC4CEE6)), lineWidth: 1.8)
            }
        }
        .accessibilityHidden(true)
    }
}
