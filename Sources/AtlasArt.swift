import SwiftUI

/// The diagram and its SVG export share the same small vector drawings.
/// Nothing from a device or controller can supply artwork or SVG markup.
enum AtlasInk {
    case ink, face, light, blue, deep, paper, green, muted, guide, violet, teal, orange
    case silver, alloy, steel, graphite, socket, brass, led, pcb, white, marine, ocean, sky, shadow
    func hex(dark: Bool) -> String {
        switch self {
        case .silver: return "E8ECF2"
        case .alloy: return "BEC6D0"
        case .steel: return "788698"
        case .graphite: return "364253"
        case .socket: return "111A28"
        case .brass: return "F8BC57"
        case .led: return "60E9AD"
        case .pcb: return "208263"
        case .white: return "FFFFFF"
        case .marine: return "266ADC"
        case .ocean: return "143274"
        case .sky: return "66D0FA"
        case .shadow: return dark ? "15191F" : "D6DDE6"
        case .ink: return dark ? "E3EFFF" : "243E5D"
        case .face: return dark ? "47658A" : "BDD7F2"
        case .light: return dark ? "284769" : "E4F1FF"
        case .blue: return dark ? "56AFFF" : "1574E6"
        case .deep: return dark ? "B7D9FF" : "145AAB"
        case .paper: return dark ? "1A293C" : "FFFFFF"
        case .green: return dark ? "5AD5AB" : "198763"
        case .muted: return dark ? "AEBDCF" : "566D85"
        case .guide: return dark ? "738CA9" : "8BA9CA"
        case .violet: return dark ? "BBA4FF" : "7657BA"
        case .teal: return dark ? "54CFC9" : "1B868B"
        case .orange: return dark ? "FFBF65" : "A96108"
        }
    }
    func color(_ scheme: ColorScheme) -> Color {
        let code = Int(hex(dark: scheme == .dark), radix: 16) ?? 0
        return Color(red: Double(code >> 16) / 255, green: Double((code >> 8) & 255) / 255, blue: Double(code & 255) / 255)
    }
}

extension AtlasGraph.Evidence {
    var ink: AtlasInk {
        switch self {
        case .observed: return .deep
        case .controller: return .guide
        case .manual: return .violet
        case .logical: return .violet
        case .lldp: return .teal
        case .inferred: return .orange
        }
    }
    var dash: [CGFloat] {
        switch self {
        case .manual: return [1, 4]
        case .logical: return [6, 4]
        case .inferred: return [7, 3, 1, 3]
        default: return []
        }
    }
}

extension AtlasLayout.Wire {
    var line: Path {
        var path = Path()
        path.move(to: start)
        let x = start.x < end.x ? CGFloat(1) : -1
        let y = start.y < end.y ? CGFloat(1) : -1
        if secondary {
            // Lift alternate cables out of the primary routing lanes.
            let p1: CGPoint, p2: CGPoint
            if start.y == end.y {
                p1 = CGPoint(x: start.x + x * 12, y: start.y - 61)
                p2 = CGPoint(x: end.x - x * 12, y: end.y - 61)
            } else {
                p1 = CGPoint(x: start.x - 54, y: start.y + y * 24)
                p2 = CGPoint(x: end.x - 54, y: end.y - y * 24)
            }
            path.addCurve(to: end, control1: p1, control2: p2)
        } else if start.x == end.x || start.y == end.y {
            path.addLine(to: end)
        } else {
            let middle = (start.y + end.y) / 2
            let radius = min(11, abs(start.x - end.x) / 2, abs(start.y - end.y) / 2)
            path.addLine(to: CGPoint(x: start.x, y: middle - radius * y))
            path.addQuadCurve(to: CGPoint(x: start.x + radius * x, y: middle),
                              control: CGPoint(x: start.x, y: middle))
            path.addLine(to: CGPoint(x: end.x - radius * x, y: middle))
            path.addQuadCurve(to: CGPoint(x: end.x, y: middle + radius * y),
                              control: CGPoint(x: end.x, y: middle))
            path.addLine(to: end)
        }
        return path
    }
}

struct AtlasDrawing {
    struct Mark {
        let path: Path
        let fill: AtlasInk?
        let outline: AtlasInk?
        let width: CGFloat
    }
    var marks = [Mark]()
    private mutating func draw(_ path: Path, _ fill: AtlasInk?, _ outline: AtlasInk?, _ width: CGFloat) {
        marks.append(Mark(path: path, fill: fill, outline: outline, width: width))
    }
    private mutating func box(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat,
                              _ radius: CGFloat, _ fill: AtlasInk, _ outline: AtlasInk? = .ink, _ weight: CGFloat = 1.8) {
        let bounds = CGRect(x: x, y: y, width: width, height: height)
        draw(Path(roundedRect: bounds, cornerRadius: radius), fill, outline, weight)
    }
    private mutating func dot(_ x: CGFloat, _ y: CGFloat, _ radius: CGFloat, _ fill: AtlasInk,
                              _ outline: AtlasInk? = nil, _ weight: CGFloat = 1.8) {
        draw(Path(ellipseIn: CGRect(x: x - radius, y: y - radius, width: 2 * radius, height: 2 * radius)), fill, outline, weight)
    }
    private mutating func line(_ points: [CGFloat], _ ink: AtlasInk = .ink, _ width: CGFloat = 1.8, fill: AtlasInk? = nil) {
        var path = Path()
        path.move(to: CGPoint(x: points[0], y: points[1]))
        for i in stride(from: 2, to: points.count, by: 2) {
            path.addLine(to: CGPoint(x: points[i], y: points[i+1]))
        }
        if fill != nil { path.closeSubpath() }
        draw(path, fill, ink, width)
    }
    private mutating func signal(_ x: CGFloat, _ y: CGFloat) {
        for i in 1...3 {
            let k = CGFloat(i)
            var wave = Path()
            wave.move(to: CGPoint(x: x - k * 4, y: y - k * 3.4))
            wave.addQuadCurve(to: CGPoint(x: x + k * 4, y: y - k * 3.4), control: CGPoint(x: x, y: y - k * 6.7))
            draw(wave, nil, .blue, 2.6)
        }
        dot(x, y, 1.9, .blue)
    }
    private mutating func metal(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, depth: CGFloat = 8, graphite: Bool = false) {
        let top: AtlasInk = graphite ? .steel : .silver
        let edge: AtlasInk = graphite ? .graphite : .steel
        let f: AtlasInk = graphite ? .graphite : .alloy
        box(x + 2, y + h - 1, w - 4, 2.6, 1.3, .shadow, nil)
        line([x + 0.4,y+1, x+5,y-depth, x+w-5,y-depth, x+w-0.4,y+1], edge, 0.85, fill: top)
        line([x+6,y-depth+1,x+w-6,y-depth+1], graphite ? .alloy : .white, 0.8)
        box(x, y, w, h, 2.4, f, edge, 1)
        line([x+2,y+0.8,x+w-2,y+0.8], graphite ? .steel : .white, 1)
        line([x+2,y+h-0.8,x+w-2,y+h-0.8], graphite ? .socket : .steel, 0.75)
    }
    private mutating func rack(_ y: CGFloat, accent: AtlasInk = .led) {
        metal(7, y, 46, 10, depth: 3, graphite: true)
        for n in 0..<6 {
            let x = CGFloat(10 + n*5)
            box(x, y+2.2, 4, 5.8, 0.4, .socket, nil)
            line([x+1,y+4,x+3,y+4], .steel, 0.7)
        }
        dot(48, y+5, 1.3, accent)
        dot(44, y+5, 0.9, .alloy)
    }

    // A 60 × 46 pt artboard is shared by the map, inspector and SVG export.
    init(_ role: AtlasGraph.Role) {
        switch role {
        case .drive:
            metal(14, 9, 32, 31, depth: 5, graphite: true)
            box(17, 11, 26, 23, 2, .steel, nil)
            box(19, 13, 22, 19, 1.5, .graphite, nil)
            box(26, 35, 8, 2.7, 1.3, .socket, nil)
            dot(40, 36, 1.1, .sky)
        case .serial:
            metal(5, 15, 50, 21, depth: 7)
            line([15,20,45,20,42,31,18,31], .steel, 1.4, fill: .graphite)
            for x in stride(from: 20, through: 40, by: 5) { dot(CGFloat(x), 23, 1.25, .brass) }
            for x in stride(from: 22, through: 37, by: 5) { dot(CGFloat(x), 28, 1.25, .brass) }
            for x in [CGFloat(10),50] { dot(x,25,2,.steel,.white,0.7) }
        case .keyboard:
            metal(2, 11, 56, 23, depth: 3)
            for r in 0..<3 {
                for c in 0..<10 { box(CGFloat(5+5*c), CGFloat(14+5*r), 4, 4, 0.8, .graphite, nil) }
            }
            box(18, 29, 24, 3, 0.9, .graphite, nil)
        case .camera:
            box(26, 26, 8, 12, 1, .steel, nil)
            box(17, 36, 26, 3, 1.4, .alloy, nil)
            box(7, 7, 46, 24, 10, .graphite, .steel, 1)
            dot(30,19,9,.socket,.alloy,1)
            dot(30,19,5,.ocean)
            dot(32,17,2,.sky)
        case .audio:
            metal(16, 7, 28, 35, depth: 4, graphite: true)
            dot(30,15,4,.socket,.alloy,1)
            dot(30,30,8,.socket,.steel,1.4)
            dot(30,30,4,.graphite)
        case .input:
            box(18, 4, 24, 38, 12, .silver, .steel, 1)
            line([30,5,30,20],.alloy,1)
            box(28, 9, 4, 9, 2, .steel, nil)
        case .peripheral:
            box(22, 3, 16, 14, 1, .alloy, .steel, 1)
            for x in [CGFloat(25),32] { box(x, 6, 3, 4, 0.6, .graphite, nil) }
            box(19, 15, 22, 26, 4, .graphite, .steel, 1)
            line([25,32,35,32], .sky, 1.5)
        case .computer:
            box(8, 4, 44, 31, 2.8, .socket, .steel, 0.8)
            box(9.5, 5.6, 41, 27, 1.3, .ocean, nil)
            var wave = Path()
            wave.move(to: CGPoint(x: 9.5, y: 29))
            wave.addCurve(to: CGPoint(x: 50.5, y: 10), control1: CGPoint(x: 23, y: 2), control2: CGPoint(x: 34, y: 29))
            wave.addLine(to: CGPoint(x: 50.5, y: 32))
            wave.addLine(to: CGPoint(x: 9.5, y: 32))
            wave.closeSubpath()
            draw(wave, .sky, nil, 0)
            var lower = Path()
            lower.move(to: CGPoint(x: 9.5, y: 18))
            lower.addCurve(to: CGPoint(x: 50.5, y: 26), control1: CGPoint(x: 33, y: 23), control2: CGPoint(x: 25, y: 7))
            lower.addLine(to: CGPoint(x: 50.5, y: 32.4))
            lower.addLine(to: CGPoint(x: 9.5, y: 32.4))
            lower.closeSubpath()
            draw(lower, .marine, nil, 0)
            var arc = Path()
            arc.move(to: CGPoint(x: 10, y: 27))
            arc.addCurve(to: CGPoint(x: 50, y: 19), control1: CGPoint(x: 32, y: 39), control2: CGPoint(x: 33, y: 18))
            draw(arc, nil, .sky, 1.2)
            box(26, 5, 8, 2.2, 1, .socket, nil)
            line([3,35,57,35,54,39,6,39], .steel, 1, fill: .alloy)
            line([4,35.5,56,35.5], .white, 0.85)
            line([24,36,36,36], .steel, 1.4)
        case .dock:
            metal(4, 20, 52, 13, depth: 11)
            for x in [CGFloat(8), 18] {
                box(x, 24, 8, 5, 0.8, .socket, nil)
                line([x+1.6,25.5,x+6.4,25.5], .sky, 1.2)
            }
            box(30, 25, 7, 2.8, 1.4, .socket, nil)
            box(39, 25, 7, 2.8, 1.4, .socket, nil)
            dot(51, 26.5, 1.1, .white)
        case .ethernet:
            line([4,25,25,25], .steel, 5)
            line([4,24.6,25,24.6], .silver, 3.5)
            box(12, 20, 11, 10, 2, .alloy, .steel, 0.8)
            metal(20, 15, 36, 22, depth: 7)
            box(25, 19, 26, 13, 0.9, .socket, nil)
            box(32, 30, 12, 4, 0.6, .socket, nil)
            for step in 0..<8 {
                let x = CGFloat(31 + step * 2)
                line([x,20,x,23.5], .brass, 1)
            }
            box(25, 32, 4, 1.9, 0.4, .led, nil)
        case .switch, .unmanaged:
            metal(1.5, 16, 57, 18, depth: 9)
            let count = role == .switch ? 6 : 4
            let width: CGFloat = role == .switch ? 6.5 : 9
            for i in 0..<count {
                let x = 9.5 + CGFloat(i) * (width + 1)
                for y in (role == .switch ? [CGFloat(19), 26] : [CGFloat(22)]) {
                    box(x, y, width, 5.6, 0.6, .socket, nil)
                    line([x+1.4,y+1,x+width-1.4,y+1], .steel, 0.7)
                    line([x+2,y+5,x+width-2,y+5], .graphite, 1.5)
                }
            }
            box(4.5, 21, 2.5, 7.5, 1, .graphite, nil)
            line([5.7,22.5,5.7,25], .sky, 1.15)
            line([20,12,40,12], .alloy, 1.1)
        case .gateway:
            dot(30, 23, 19, .light, .deep)
            line([19, 17, 41, 17], .deep, 2.5)
            line([36, 12, 41, 17, 36, 22], .deep, 2.5)
            line([41, 29, 19, 29], .blue, 2.5)
            line([24, 24, 19, 29, 24, 34], .blue, 2.5)
        case .router:
            for side in [CGFloat(-1),1] {
                let start = 30 + side*17
                line([start,25,start+4*side,5], .graphite, 3.5)
                line([start,24,start+4*side,6], .steel, 1)
            }
            metal(5, 24, 50, 12, depth: 13, graphite: true)
            for i in 0..<5 { dot(CGFloat(12+i*4), 30, 1, .led) }
            line([40,30,48,30], .sky, 1.8)
            for i in 0..<7 {
                let x = CGFloat(21 + i*3)
                line([x,15,x,19], .graphite, 0.85)
            }
        case .ap:
            dot(30, 24, 19, .alloy, .steel, 0.8)
            dot(30, 22, 18.2, .silver, .white, 0.8)
            dot(30, 22, 12, .white, .alloy, 0.9)
            dot(30, 22, 10.8, .silver, .marine, 1.7)
            dot(30, 22, 1.4, .steel)
        case .wifi: signal(30, 30)
        case .pi:
            box(8, 6, 42, 34, 3, .pcb, .graphite, 0.9)
            box(9, 19, 6, 10, 0.8, .silver, .steel, 0.8)
            for y in [CGFloat(11),25] {
                box(40, y, 13, 11, 0.9, .silver, .steel, 0.85)
                line([49,y+1,49,y+10], .alloy, 1.4)
                line([41,y+3,45,y+3], .white, 1)
            }
            box(20, 17, 13, 13, 1.4, .graphite, .socket, 0.9)
            box(22, 19, 9, 9, 1, .steel, nil)
            box(15, 8, 23, 5.5, 0.6, .graphite, nil)
            for i in 0...8 {
                let x = 16.7 + CGFloat(i)*2.45
                line([x,9.5,x,12], .brass, 1)
            }
            for x in [CGFloat(12),36] { dot(x, 35.5, 1.7, .brass, .graphite, 0.6) }
            box(20, 35, 10, 5.5, 0.6, .alloy, nil)
            box(35, 18, 3, 8, 0.5, .graphite, nil)
        case .storage:
            metal(10, 9, 40, 32, depth: 5, graphite: true)
            for x in [CGFloat(13),22,31] {
                box(x, 12, 8, 26, 1, .steel, .socket, 0.9)
                box(x+1, 13, 6, 20, 0.6, .graphite, nil)
                line([x+2,35,x+6,35], .socket, 1.4)
                line([x+2,16,x+6,16], .steel, 1)
            }
            for y in [CGFloat(15),19,23] { dot(44.5, y, 1.0, .led) }
            dot(44.5, 34, 2.1, .socket, .sky, 1)
        case .printer:
            box(15, 4, 30, 23, 1, .white, .steel, 1)
            line([21, 10, 39, 10], .alloy)
            metal(6, 19, 48, 16, depth: 5)
            dot(47, 23, 1.6, .pcb)
            box(12, 26, 36, 6, 1, .graphite, nil)
            line([18,28,42,28,46,41,14,41], .steel, 0.8, fill: .white)
            line([21, 33, 39, 33], .steel, 1.1)
            line([21, 37, 32, 37], .alloy, 1.2)
        case .server, .proxmox:
            rack(6)
            rack(18)
            rack(30, accent: role == .proxmox ? .brass : .led)
            if role == .proxmox {
                box(41, 26, 15, 15, 3, .marine, .white, 1)
                line([45,37,45,30,50,30,52,32,50,34,45,34], .white, 1.8)
            }
        case .vm, .container:
            box(8, 6, 35, 25, 3, .face)
            box(17, 14, 35, 25, 3, .paper)
            line([18, 20, 51, 20], .ink)
            line([24, 25, 28, 29, 24, 33], .blue, 2)
            line([32, 33, 39, 33], .blue, 2)
        case .kubernetes:
            var outline = Path()
            for i in 0..<7 {
                let angle = CGFloat(i) * 2 * .pi / 7
                let point = CGPoint(x: 30 + sin(angle) * 21, y: 23 - cos(angle) * 21)
                if i == 0 { outline.move(to: point) } else { outline.addLine(to: point) }
            }
            outline.closeSubpath()
            draw(outline, .blue, .deep, 1.6)
            dot(30, 23, 10, .blue, .paper, 2.3)
            for i in 0..<7 {
                let angle = CGFloat(i) * 2 * .pi / 7
                line([30, 23, 30 + sin(angle) * 14, 23 - cos(angle) * 14], .paper, 1.7)
            }
            dot(30, 23, 3.2, .blue, .paper)
        case .tunnel, .interface, .unknown, .tailnet, .client:
            dot(30, 23, 18, .light, .ink)
            line([12, 23, 48, 23], .deep)
            draw(Path(ellipseIn: CGRect(x: 22, y: 5, width: 16, height: 36)), nil, .deep, 1.8)
            if role == .tunnel {
                box(36, 23, 10, 16, 5, .light)
                box(32, 30, 18, 12, 2, .face)
            }
        }
    }
}

struct AtlasIcon: View {
    let role: AtlasGraph.Role
    @Environment(\.colorScheme) var scheme
    var body: some View {
        Canvas { context, size in
            context.scaleBy(x: size.width / 60, y: size.height / 46)
            for mark in AtlasDrawing(role).marks {
                if let fill = mark.fill { context.fill(mark.path, with: .color(fill.color(scheme))) }
                if let ink = mark.outline {
                    context.stroke(mark.path, with: .color(ink.color(scheme)),
                                   style: StrokeStyle(lineWidth: mark.width, lineCap: .round, lineJoin: .round))
                }
            }
        }.aspectRatio(60 / 46, contentMode: .fit).accessibilityHidden(true)
    }
}
