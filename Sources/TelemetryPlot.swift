import SwiftUI

enum TrafficRange: String, CaseIterable {
    case minute = "1 min", five = "5 min", fifteen = "15 min"
    var seconds: Double {
        switch self {
        case .minute: return 60
        case .five: return 300
        case .fifteen: return 900
        }
    }
}

struct TrafficPlot: View {
    let points: ArraySlice<TrafficHistory.Rate>
    let range: TrafficRange
    let capacity: Double?
    let running: Bool
    var replay: ReplayTrack? = nil
    var cursor: Binding<Date?>? = nil
    @State private var fraction: Double?
    private let colors: [Color] = [.blue, .orange]

    static func rate(_ value: Double?) -> String {
        guard let value = value, value.isFinite && value >= 0 else { return "—" }
        let units = ["b/s", "kb/s", "Mb/s", "Gb/s", "Tb/s"]
        var amount = value, i = 0
        while amount >= 1000 && i < units.count - 1 { amount /= 1000; i += 1 }
        return amount.formatted(.number.precision(.fractionLength(0...1))) + " " + units[i]
    }

    private var ceiling: Double {
        let peak = points.reduce(1.0) { max($0, $1.sent, $1.received) }
        let magnitude = pow(10.0, floor(log10(peak)))
        return ([1.0, 2.0, 2.5, 5.0, 10.0].first { magnitude * $0 >= peak } ?? 10) * magnitude
    }

    private var reading: TrafficHistory.Rate? {
        if let replay { return replay.reading(at: cursor?.wrappedValue ?? replay.end)?.rate }
        guard let end = points.last?.time, let fraction = fraction else { return points.last }
        let target = end - (1 - fraction) * range.seconds
        guard let nearest = points.min(by: { abs($0.time - target) < abs($1.time - target) }),
              abs(nearest.time - target) <= 2 else { return points.last }
        return nearest
    }

    var body: some View {
        let selected = reading
        let maxRate = ceiling
        let age = replay == nil ? (points.last?.time ?? 0) - (selected?.time ?? 0) : 0
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 14) {
                metric("Received", value: selected?.received, color: colors[0], icon: "arrow.down")
                metric("Sent", value: selected?.sent, color: colors[1], icon: "arrow.up")
                Spacer(minLength: 0)
                if age > 0 {
                    Text("−\(Int(age.rounded())) s").font(.callout).monospacedDigit().foregroundColor(.secondary)
                }
            }
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .trailing, spacing: 0) {
                    Text(Self.rate(maxRate))
                    Spacer()
                    Text(Self.rate(maxRate / 2))
                    Spacer()
                    Text("0")
                }.fixedSize(horizontal: true, vertical: false).frame(height: 158)
                VStack(spacing: 6) {
                    graph(maxRate, selected: selected)
                        .frame(height: 146).padding(.top, 6)
                    HStack {
                        Text("−" + range.rawValue)
                        Spacer()
                        Text(running ? "Now" : "End")
                    }
                }
            }.font(.caption).monospacedDigit().foregroundColor(.secondary)
        }
    }

    private func metric(_ name: String, value: Double?, color: Color, icon: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                Image(systemName: icon).foregroundColor(color).fontWeight(.bold)
                Text(name).fontWeight(.medium)
                if let value = value, let capacity = capacity, capacity > 0 {
                    Text((value / capacity).formatted(.percent.precision(.fractionLength(0...1))) + " of link")
                        .font(.caption).foregroundColor(.secondary)
                }
            }
            Text(Self.rate(value)).font(.system(size: 23, weight: .medium, design: .rounded)).monospacedDigit()
        }.frame(minWidth: 138, alignment: .leading).accessibilityElement(children: .combine)
    }

    private func graph(_ maximum: Double, selected: TrafficHistory.Rate?) -> some View {
        GeometryReader { bounds in
            Canvas { context, size in
                for i in 0...4 {
                    let y = size.height * CGFloat(i) / 4
                    var grid = Path()
                    grid.move(to: CGPoint(x: 0, y: y))
                    grid.addLine(to: CGPoint(x: size.width, y: y))
                    context.stroke(grid, with: .color(.secondary.opacity(i == 4 ? 0.4 : 0.2)), lineWidth: 0.7)
                }
                guard let end = replay?.end.timeIntervalSinceReferenceDate ?? points.last?.time else { return }
                func x(_ time: Double) -> CGFloat { size.width * (1 - (end - time) / range.seconds) }
                if let replay {
                    for event in replay.events {
                        let x = x(event.date.timeIntervalSinceReferenceDate)
                        let marker = CGRect(x: x - 1, y: 0, width: 2, height: size.height)
                        context.fill(Path(marker), with: .color(.secondary.opacity(event.kind == .gap ? 0.4 : 0.2)))
                    }
                    let selectedX = x((cursor?.wrappedValue ?? replay.end).timeIntervalSinceReferenceDate)
                    context.fill(Path(CGRect(x: selectedX - 0.75, y: 0, width: 1.5, height: size.height)), with: .color(.primary))
                }
                for direction in 0...1 {
                    func position(_ rate: TrafficHistory.Rate) -> CGPoint {
                        let y = size.height * (1 - (direction == 0 ? rate.received : rate.sent) / maximum)
                        return CGPoint(x: x(rate.time), y: y)
                    }
                    let color = colors[direction]
                    var path = Path()
                    var segment: Int?
                    for point in points {
                        if point.segment != segment { path.move(to: position(point)) }
                        else { path.addLine(to: position(point)) }
                        segment = point.segment
                    }
                    if replay == nil, let first = points.first {
                        var area = path
                        area.addLine(to: CGPoint(x: size.width, y: size.height))
                        area.addLine(to: CGPoint(x: x(first.time), y: size.height))
                        area.closeSubpath()
                        context.fill(area, with: .linearGradient(Gradient(colors: [color.opacity(0.25), color.opacity(0.035)]),
                                                                  startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
                    }
                    context.stroke(path, with: .color(color),
                                   style: StrokeStyle(lineWidth: 1.7, lineJoin: .round, dash: direction == 0 ? [] : [5, 2]))
                    if let point = selected {
                        let p = position(point)
                        if direction == 0 && fraction != nil && replay == nil {
                            let cursor = CGRect(x: p.x - 0.5, y: 0, width: 1, height: size.height)
                            context.fill(Path(cursor), with: .color(.secondary.opacity(0.55)))
                        }
                        let dot = CGRect(x: p.x - 3, y: p.y - 3, width: 6, height: 6)
                        context.fill(Path(ellipseIn: dot), with: .color(color))
                    }
                }
            }
            .contentShape(Rectangle())
            .onTapGesture(coordinateSpace: .local) { location in
                if let replay {
                    let fraction = min(1, max(0, location.x / max(1, bounds.size.width)))
                    cursor?.wrappedValue = replay.end.addingTimeInterval((fraction - 1) * range.seconds)
                }
            }
            .onContinuousHover { phase in
                guard replay == nil else { return }
                switch phase {
                case .active(let location): fraction = min(1, max(0, location.x / max(1, bounds.size.width)))
                case .ended: fraction = nil
                }
            }
            .overlay {
                if points.isEmpty {
                    Text(running ? "Waiting for two readings…" : "No readings").font(.callout)
                }
            }
        }
        .help((replay == nil ? "Point to a reading" : "Select a time") + " for details. Received is solid blue. Sent is dashed orange.")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Throughput over \(range.rawValue)")
        .accessibilityValue("Peak received \(Self.rate(points.map(\.received).max())), peak sent \(Self.rate(points.map(\.sent).max()))")
    }
}
