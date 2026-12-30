import SwiftUI

enum ActivityClock {
    static func stamp(_ date: Date, sample: Bool, includeDate: Bool = false) -> String {
        var format = Date.FormatStyle(date: includeDate ? .abbreviated : .omitted, time: .standard)
        if sample { format.timeZone = TimeZone(secondsFromGMT: 0)! }
        return format.format(date) + (sample ? " UTC" : "")
    }
}

struct ReplayView: View {
    @ObservedObject var recorder: ReplayBuffer
    let track: ReplayTrack
    let sample: Bool
    @State private var cursor: Date?
    @State private var clearing = false

    private var start: Date { track.end.addingTimeInterval(-track.range.seconds) }
    private var time: Date { min(track.end, max(start, cursor ?? track.end)) }
    private var offset: Binding<Double> {
        Binding(get: { time.timeIntervalSince(start) },
                set: { cursor = start.addingTimeInterval($0) })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ViewThatFits(in: .horizontal) {
                HStack { title; Spacer(); controls }
                VStack(alignment: .leading, spacing: 8) { title; controls }
            }
            if let issue = recorder.issue {
                Label(issue, systemImage: "info.circle").foregroundColor(.secondary)
            }
            TrafficPlot(points: track.readings.map(\.rate)[...], range: track.range, capacity: nil,
                        running: !recorder.paused && !sample, replay: track,
                        cursor: Binding(get: { time }, set: { cursor = $0 }))
            HStack {
                Text(ActivityClock.stamp(time, sample: sample)).monospacedDigit().fixedSize()
                Slider(value: offset, in: 0...track.range.seconds)
                    .accessibilityLabel("Replay time")
                    .accessibilityAdjustableAction { direction in
                        cursor = max(start, min(track.end, time.addingTimeInterval(direction == .increment ? 1 : -1)))
                    }
                    .accessibilityValue(ActivityClock.stamp(time, sample: sample))
                Button("Latest") { cursor = nil }.disabled(cursor == nil)
            }
            if let point = track.reading(at: time) {
                Text("Received \(point.received.formatted()) bytes · Sent \(point.sent.formatted()) bytes in \(point.duration.formatted(.number.precision(.fractionLength(1)))) s")
                    .monospacedDigit().foregroundColor(.secondary)
            } else {
                Label("No reading at this time", systemImage: "minus.circle").foregroundColor(.secondary)
            }
            Divider()
            events
            Divider()
            if !sample {
                Toggle("Show current traffic rates in the menu bar", isOn: $recorder.showRates)
            }
            Text(sample ? "Simulated readings and events. The sample never reads live counters." :
                "Recording follows \(track.interface) while you use other views. Shortening retention discards older readings. Paused data still expires. Stop and clear to use another interface.")
                .font(.callout).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .alert("Stop and clear replay?", isPresented: $clearing) {
            Button("Cancel", role: .cancel) {}
            Button("Stop and clear", role: .destructive) { recorder.reset() }
        } message: {
            Text("Discard this in-memory recording. Saved setups and incident history will stay unchanged.")
        }
    }

    @ViewBuilder private var events: some View {
        Text("Connection events").font(.headline)
        if track.events.isEmpty {
            Text("No events in this interval.").foregroundColor(.secondary)
        }
        LazyVStack(alignment: .leading, spacing: 4) {
            ForEach(track.events.reversed()) { mark in
                Button { cursor = mark.date } label: {
                    HStack(spacing: 10) {
                        Text(ActivityClock.stamp(mark.date, sample: sample)).monospacedDigit()
                        Image(systemName: icon(mark.kind)).foregroundColor(.secondary).frame(width: 16)
                        Text(mark.kind == .gap ? "Gap · " + mark.title : mark.title)
                        Spacer()
                    }.padding(.vertical, 5).padding(.horizontal, 6).contentShape(Rectangle())
                }.buttonStyle(.plain)
                    .background(cursor == mark.date ? Color.accentColor.opacity(0.14) : Color.clear, in: RoundedRectangle(cornerRadius: 5))
                    .accessibilityHint("Show the counter interval at this event")
            }
        }
    }

    private var title: some View {
        Label("Replay · " + track.interface, systemImage: "clock.arrow.circlepath").font(.headline)
    }

    private var controls: some View {
        HStack(spacing: 10) {
            Picker("Keep", selection: Binding(get: { track.range }, set: { recorder.retain($0) })) {
                ForEach(TrafficRange.allCases, id: \.self) { value in Text(value.rawValue).tag(value) }
            }.fixedSize().accessibilityLabel("Recording retention")
            if !sample {
                Button(recorder.paused ? "Resume" : "Pause") { recorder.togglePause() }
            }
            Button("Stop and clear") { clearing = true }
        }
    }

    private func icon(_ kind: ReplayTrack.Mark.Kind) -> String {
        switch kind {
        case .gap: return "pause.circle"
        case .route: return "arrow.triangle.branch"
        case .link: return "cable.connector"
        case .device: return "externaldrive"
        }
    }
}
