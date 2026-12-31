import SwiftUI

extension ConnectionRoom {
    private struct Hop {
        var title: String
        var caption: String
        var role: AtlasGraph.Role
        var target: UUID?
    }
    private func hops(_ snapshot: NetworkSnapshot) -> [Hop] {
        let records = connectionHardware
        let chain = AtlasGraph.accessories(records, for: snapshot.link.id, saved: app.showingSaved)
        var path = [Hop(title: "This Mac", caption: snapshot.link.id, role: .computer)]
        for device in chain.dropLast() {
            path.append(.init(title: device.name, caption: device.device.transport, role: .dock, target: device.id))
        }
        let usb = chain.last?.device.link.map { "USB " + $0 }
        path.append(.init(title: chain.last?.name ?? snapshot.link.kind, caption: usb ?? snapshot.link.status,
                          role: AtlasGraph.Role(snapshot.link.kind), target: chain.last?.id))
        if let report = snapshot.infrastructure, report.matches(snapshot.link), !report.isOld(at: snapshot.date),
           let port = report.reportedSwitch {
            path.append(.init(title: report.node(port.device)?.name ?? "Switch", caption: "Port " + port.name, role: .switch))
        } else if let neighbor = snapshot.neighbor {
            path.append(.init(title: neighbor, caption: "LLDP", role: .switch))
        }
        return path
    }
    func path(_ guide: ConnectionGuide) -> some View {
        let snapshot = guide.snapshot
        let route = hops(snapshot)
        let changed = guide.changes.contains { ["Ethernet media", "Reported switch port"].contains($0.field) }
        return VStack(spacing: 10) {
            Divider()
            HStack(spacing: 0) {
                ForEach(Array(route.enumerated()), id: \.offset) { index, hop in
                    let last = index == route.count - 1
                    hopView(hop, highlight: last && changed)
                        .background(GeometryReader { proxy in
                            if !last {
                                let affected = index == route.count - 2 && changed
                                let length = max(0, proxy.size.width - 60)
                                Rectangle().fill(affected ? amber : Color.secondary.opacity(contrast == .increased ? 1 : 0.6))
                                    .frame(width: length, height: affected ? 2.5 : 1.5)
                                    .position(x: proxy.size.width, y: 25)
                            }
                        })
                }
            }
            HStack(spacing: 10) {
                let link = snapshot.link
                if !link.media.isEmpty {
                    Text("Negotiated " + link.kind + " · " + link.media).fontWeight(.medium)
                } else if link.kind == "Ethernet" {
                    Text("Ethernet link speed unavailable").foregroundColor(.secondary)
                } else if let security = link.wifiSecurity {
                    Text("Wi-Fi security · " + security)
                }
                Spacer(minLength: 0)
                if !app.showingSaved {
                    if let source = ConnectionTraffic.source(app, snapshot: snapshot, foreground: foreground) {
                        ConnectionTraffic(source: source, replay: app.replay).id(source)
                    }
                    Button("Activity") { app.openPage(.traffic) }.buttonStyle(.link)
                        .accessibilityLabel("Activity on " + link.id)
                }
            }.font(.callout)
        }
    }

    @ViewBuilder private func hopView(_ hop: Hop, highlight: Bool) -> some View {
        let icon = VStack(spacing: 3) {
            AtlasIcon(role: hop.role).frame(width: 65, height: 49)
            Text(hop.title).fontWeight(.semibold).lineLimit(1)
            Text(hop.caption).font(.callout).foregroundColor(highlight ? amber : .secondary)
                .lineLimit(1).monospacedDigit()
        }.frame(maxWidth: .infinity).contentShape(Rectangle()).help(hop.title + " · " + hop.caption)
        if app.showingSaved && hop.role != .switch {
            icon.accessibilityElement(children: .combine)
        } else {
            Button {
                if hop.role == .switch { app.portFocus = .station("mac") }
                else if let record = hop.target { app.navigate(record) }
                else { app.openPage(.overview) }
            } label: { icon }
            .buttonStyle(.plain).accessibilityLabel(hop.title + ", " + hop.caption)
            .accessibilityHint(hop.role == .switch ? "Select this Mac’s reported port" : "Inspect connection details")
        }
    }

    func unknown(_ guide: ConnectionGuide) -> some View {
        let snapshot = guide.snapshot
        let title = snapshot.neighbor.map { "LLDP · " + $0 } ?? "Switch port unknown"
        return VStack(alignment: .leading, spacing: 8) {
            Divider()
            HStack {
                Label(title, systemImage: "point.3.connected.trianglepath.dotted").font(.headline)
                Spacer()
                if !app.showingSaved && !app.demo {
                    Button("Find my port…") { app.openPage(.map) }
                }
            }
            if guide.expired {
                Text("Report expired" + (net.inventory?.date.map { " · " + app.stamp($0) } ?? "") +
                     ". Read the source again to verify the port.").foregroundColor(amber)
            } else if let report = snapshot.infrastructure, report.matches(snapshot.link), report.offlineAttachment {
                Text("The report lists an attachment and an offline device or port. Read the source again to verify the connection.")
                    .foregroundColor(amber).fixedSize(horizontal: false, vertical: true)
            } else if snapshot.neighbor == nil {
                Text(app.showingSaved ? "This version has no verified switch assignment." :
                    "No switch assignment reported for " + snapshot.link.id + ". A local address alone can’t identify a port.")
                    .foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            if !app.showingSaved && !app.demo {
                DisclosureGroup("Switch sources") {
                    HStack {
                        Button("Sources…") { app.openPage(.providers) }
                        Button("Import report…") { net.openReport() }
                        Button("Read local LLDP") { net.readNotice() }
                        Spacer()
                    }.padding(.vertical, 5)
                }
            }
        }
    }

    func ports(_ face: PortFace) -> some View {
        let selected = face.jack(for: app.portFocus)
        let count = face.jacks.filter(\.up).count
        return VStack(alignment: .leading, spacing: 10) {
            Divider()
            HStack {
                Text(face.name).font(.headline).lineLimit(1)
                Text("\(count) active · \(face.jacks.count) reported").foregroundColor(.secondary)
                Spacer()
                if face.grid {
                    Picker("Port display", selection: $list) {
                        Image(systemName: "square.grid.3x2").tag(false).accessibilityLabel("Numbered ports")
                        Image(systemName: "list.bullet").tag(true).accessibilityLabel("Port list")
                    }.labelsHidden().pickerStyle(.segmented).frame(width: 80)
                }
            }
            if list || !face.grid {
                Text("Reported ports · physical layout unknown").font(.caption).foregroundColor(.secondary)
                portList(face, selected: selected)
            } else {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 5), count: 8), spacing: 5) {
                    ForEach(face.jacks) { jack in
                        portButton(jack, selected: selected?.id == jack.id, mac: face.mac == jack.id)
                    }
                }.padding(7).background(surface, in: RoundedRectangle(cornerRadius: 9))
                .overlay(RoundedRectangle(cornerRadius: 9).stroke(Color.secondary.opacity(0.22)))
                .onMoveCommand { direction in
                    let delta = direction == .up ? -8 : direction == .down ? 8 : direction == .left ? -1 : 1
                    let index = (face.jacks.firstIndex { $0.id == selected?.id } ?? 0) + delta
                    if face.jacks.indices.contains(index) { choose(face.jacks[index]) }
                }
            }
            if let jack = selected {
                let node = jack.client
                HStack(spacing: 12) {
                    AtlasIcon(role: AtlasGraph.Role(node?.role ?? "switch")).frame(width: 42, height: 34)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Port " + jack.id + "  ·  " + jack.title).fontWeight(.semibold).lineLimit(1)
                        let details = [node?.ip, jack.vlan.map { "VLAN " + $0 }, jack.speed, jack.info?.poe].compactMap { $0 }
                        Text(details.isEmpty ? "No client information" : details.joined(separator: "   ·   ")).monospacedDigit().textSelection(.enabled)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 3) {
                        Text(face.map.provider ?? "Reported connection").lineLimit(1)
                        Text(face.map.date.map(app.stamp) ?? "Time unavailable").font(.callout).foregroundColor(.secondary)
                    }
                }
            } else { Text("No comparable port for this selection in the report.").foregroundColor(.secondary) }
        }
    }
    private func portList(_ face: PortFace, selected: PortFace.Jack?) -> some View {
        ScrollView {
            LazyVStack(spacing: 2) {
                ForEach(face.jacks) { jack in
                    let chosen = selected?.id == jack.id
                    Button { choose(jack) } label: {
                        HStack {
                            Text(jack.id).frame(minWidth: 52, alignment: .leading)
                            Text(jack.title).lineLimit(1)
                            Spacer()
                            Text(jack.speed ?? "—")
                            Text(jack.vlan.map { "VLAN " + $0 } ?? "—")
                        }.padding(6).contentShape(Rectangle())
                    }.buttonStyle(.plain).background(chosen ? Color.blue.opacity(0.14) : Color.clear)
                    .accessibilityLabel(Text(jack.spokenName))
                    .accessibilityAddTraits(chosen ? .isSelected : [])
                }
            }
        }.frame(height: min(166, CGFloat(face.jacks.count * 32)))
    }

    private func portButton(_ jack: PortFace.Jack, selected: Bool, mac: Bool) -> some View {
        Button { choose(jack) } label: {
            HStack(spacing: 5) {
                Image(systemName: mac ? "laptopcomputer" : (jack.up ? "circle.fill" : "minus"))
                    .font(.system(size: mac ? 12 : 7, weight: .semibold))
                    .foregroundColor(selected ? .white : (jack.up ? .blue : .secondary))
                Text(jack.id).font(.system(.body, design: .monospaced).weight(jack.up ? .semibold : .regular))
            }.frame(maxWidth: .infinity).frame(height: 32)
                .foregroundColor(selected ? .white : jack.up ? .primary : .secondary)
                .background(selected ? Color.blue : panel, in: RoundedRectangle(cornerRadius: 5))
                .overlay(RoundedRectangle(cornerRadius: 5).stroke(selected ? Color.blue : Color.secondary.opacity(contrast == .increased ? 0.8 : 0.24)))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).help("Port " + jack.id + " · " + jack.title)
            .accessibilityLabel(Text(jack.spokenName))
            .accessibilityAddTraits(selected ? .isSelected : [])
    }
    private func choose(_ jack: PortFace.Jack) {
        app.portFocus = jack.focus
    }
}

extension NetworkSnapshot.Change {
    enum Source { case local, lldp, bonjour, report }

    // A provider's display name cannot turn its data into a local reading.
    var source: Source {
        if key?.hasPrefix("Bonjour\u{1f}") == true { return .bonjour }
        if field == "LLDP neighbor" { return .lldp }
        return key == nil ? .local : .report
    }

    func origin(_ reading: NetworkSnapshot) -> String {
        switch source {
        case .local: return "macOS"
        case .lldp: return "LLDP"
        case .bonjour: return "Bonjour"
        case .report: return reading.infrastructure?.provider ?? "Report"
        }
    }

    func observed(_ reading: NetworkSnapshot) -> Date? {
        switch source {
        case .local: return reading.linkDate
        case .lldp: return reading.neighborDate
        case .bonjour: return reading.servicesDate
        case .report: return reading.infrastructure?.date
        }
    }
}

/// Removing or replacing this view discards both counter samples. A new path,
/// session or foreground interval must supply its own pair before showing a rate.
struct ConnectionTraffic: View {
    enum Source: Hashable {
        case sample(slow: Bool)
        case local(String, String, UUID)
    }
    let source: Source
    @ObservedObject var replay: ReplayBuffer
    @State private var visibleSince = Date()

    static func source(_ app: Pilot, snapshot: NetworkSnapshot, foreground: Bool) -> Source? {
        let net = app.network
        let link = snapshot.link
        guard !app.showingSaved, snapshot.id != net.baseline?.id, !net.stale,
              link.status != "Inactive", net.selected == link,
              snapshot.sessionID == net.sessionID, let observed = net.observed, snapshot.linkDate == observed else { return nil }
        if app.demo && net.sample { return .sample(slow: link.media == "100 Mb/s") }
        guard !app.demo, !net.sample, foreground, app.showingWindow, !app.cadence.expired(observed, now: net.clock) else { return nil }
        return .local(link.id, link.anchor + "|" + link.media, net.sessionID)
    }

    var body: some View {
        Group {
            switch source {
            case .sample(let slow):
                let history = slow ? TelemetrySample.reduced : TelemetrySample.standard
                Text("Sample download · " + TrafficPlot.rate(history.points.last?.received))
            case .local(let id, _, _):
                if let track = replay.track, track.interface == id, !replay.paused {
                    // Replay already owns this poll. Never reuse an interval
                    // that started before the foreground view appeared.
                    if let rate = track.foregroundRate(since: visibleSince, now: Date()) {
                        Text("Measured download · " + TrafficPlot.rate(rate.received))
                    } else {
                        Text("Measuring download…")
                    }
                } else {
                    ForegroundDownload(interface: id, sample: replay.sample)
                }
            }
        }.monospacedDigit().foregroundColor(.secondary)
    }
}

private struct ForegroundDownload: View {
    let interface: String
    let sample: (String) async -> TelemetryCounters?
    @State private var rate: String?
    @State private var unavailable = false

    var body: some View {
        Text(rate.map { "Measured download · " + $0 } ?? (unavailable ? "Download unavailable" : "Measuring download…"))
            .task {
                rate = nil
                unavailable = false
                var history = TrafficHistory()
                while !Task.isCancelled {
                    let counters = await sample(interface)
                    guard !Task.isCancelled else { return }
                    history.ingest(counters)
                    unavailable = counters?.up != true
                    rate = history.points.last.map { TrafficPlot.rate($0.received) }
                    do { try await Task.sleep(nanoseconds: 1_000_000_000) } catch { return }
                }
            }
    }
}
