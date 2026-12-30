import SwiftUI

extension ConnectionRoom {
    private struct Hop {
        var title: String
        var caption: String
        var role: AtlasGraph.Role
        var target: UUID?
    }
    private func hops(_ snapshot: NetworkSnapshot) -> [Hop] {
        let records = app.showingSaved ? (app.activePlace?.records ?? []) : app.currentHardware
        let chain = AtlasGraph.accessories(records, for: snapshot.link.id, saved: app.showingSaved)
        var path = [Hop(title: "This Mac", caption: snapshot.link.id, role: .computer)]
        for device in chain.dropLast() {
            path.append(.init(title: device.name, caption: device.device.transport, role: .dock, target: device.id))
        }
        let usb = chain.last?.device.link.map { "USB " + $0 }
        path.append(.init(title: chain.last?.name ?? snapshot.link.kind, caption: usb ?? snapshot.link.status,
                          role: AtlasGraph.Role(snapshot.link.kind), target: chain.last?.id))
        if let report = snapshot.infrastructure, let port = report.reportedSwitch {
            path.append(.init(title: report.node(port.device)?.name ?? "Switch", caption: "Port " + port.name, role: .switch))
        } else if let neighbor = snapshot.neighbor {
            path.append(.init(title: neighbor, caption: "LLDP", role: .switch))
        }
        return path
    }
    func path(_ snapshot: NetworkSnapshot) -> some View {
        let route = hops(snapshot)
        let traffic = snapshot.link.media == "100 Mb/s" ? TelemetrySample.reduced : TelemetrySample.standard
        let download = app.showingSaved ? nil : (app.demo ? TrafficPlot.rate(traffic.points.last?.received) : rate)
        let changed = !app.showingSaved && changes.contains { ["Ethernet media", "Reported switch port"].contains($0.field) }
        return VStack(spacing: 12) {
            Divider()
            HStack(spacing: 0) {
                ForEach(Array(route.enumerated()), id: \.offset) { index, hop in
                    let last = index == route.count - 1
                    Button {
                        if let record = hop.target { app.navigate(record) }
                        else if hop.role == .switch { app.portFocus = "mac" }
                        else { app.openPage(.overview) }
                    } label: {
                        VStack(spacing: 3) {
                            AtlasIcon(role: hop.role).frame(width: 65, height: 49)
                            Text(hop.title).fontWeight(.semibold).lineLimit(1)
                            Text(hop.caption).font(.callout).foregroundColor(last && changed ? amber : .secondary)
                                .lineLimit(1).monospacedDigit()
                        }.frame(maxWidth: .infinity).contentShape(Rectangle())
                    }.buttonStyle(.plain).help(hop.title + " · " + hop.caption)
                    .background(GeometryReader { proxy in
                        if !last {
                            let affected = index == route.count - 2 && changed
                            let length = max(0, proxy.size.width - 60)
                            Rectangle().fill(affected ? amber : Color.secondary.opacity(0.6))
                                .frame(width: length, height: affected ? 2.5 : 1.5)
                                .position(x: proxy.size.width, y: 25)
                        }
                    })
                }
            }
            HStack {
                if !snapshot.link.media.isEmpty {
                    Text("Negotiated " + snapshot.link.kind + " · " + snapshot.link.media).fontWeight(.medium)
                } else { Text(snapshot.link.kind + " rate unavailable") }
                Spacer()
                if let download {
                    Text("Measured ↓ " + download).monospacedDigit().foregroundColor(.secondary)
                }
                if !app.showingSaved { Button("Activity") { app.openPage(.traffic) }.buttonStyle(.link) }
            }.font(.callout)
            Divider()
        }
    }
    func unknown(_ snapshot: NetworkSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Label(snapshot.neighbor == nil ? "Switch port unknown" : "LLDP · " + (snapshot.neighbor ?? ""), systemImage: "point.3.connected.trianglepath.dotted").font(.headline)
            Text(!app.showingSaved && net.mapOld ? "The last switch report expired. Read the source again to verify the port." :
                 "macOS reports local settings. A client address alone cannot identify a socket. Add a dated switch report, an LLDP neighbor or a label you verified yourself.")
                .foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
            if !app.showingSaved && !app.demo {
                HStack {
                    Button("Find my port…") { app.openPage(.map) }
                    Button("Controller…") { app.openPage(.providers) }
                    Button("Import report…") { net.openReport() }
                    Button("Read local LLDP") { net.readNotice() }
                }
            }
        }
    }

    func ports(_ face: PortFace, _ snapshot: NetworkSnapshot) -> some View {
        let selected = face.jack(for: app.portFocus)
        let count = face.jacks.filter(\.up).count
        return VStack(alignment: .leading, spacing: 11) {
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
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(face.jacks) { jack in
                            Button { choose(jack) } label: {
                                HStack {
                                    Text(jack.id).frame(minWidth: 52, alignment: .leading)
                                    Text(jack.title).lineLimit(1)
                                    Spacer()
                                    Text(jack.speed ?? "—")
                                    Text(jack.vlan.map { "VLAN " + $0 } ?? "—")
                                }.padding(6).contentShape(Rectangle())
                            }.buttonStyle(.plain).background(selected?.id == jack.id ? Color.blue.opacity(0.14) : .clear)
                        }
                    }
                }.frame(height: min(166, CGFloat(face.jacks.count * 32)))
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
                let node = jack.stations.first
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
                .overlay(RoundedRectangle(cornerRadius: 5).stroke(selected ? Color.blue : Color.secondary.opacity(0.24)))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).help("Port " + jack.id + " · " + jack.title)
            .accessibilityLabel("Port " + jack.id + ", " + jack.title + ", " + (jack.info?.state ?? "state unavailable"))
            .accessibilityAddTraits(selected ? .isSelected : [])
    }
    private func choose(_ jack: PortFace.Jack) {
        app.portFocus = jack.stations.count == 1 ? jack.stations[0].id : "#port:" + jack.id
    }
    var review: some View {
        VStack(alignment: .leading, spacing: 9) {
            Divider()
            HStack {
                Text("Saved → Current").font(.headline)
                Spacer()
                Button("Timeline") { app.go(.timeline) }.buttonStyle(.link)
                Button("Check again") { app.checkAgain() }.buttonStyle(.borderedProminent)
                    .disabled(net.busy || net.baseline == nil).keyboardShortcut("r")
            }
            if let status = app.checkStatus {
                Label(status.rawValue, systemImage: [.recovered,.matching].contains(status) ? "checkmark.circle" : "info.circle")
                    .fontWeight(.semibold)
                if status == .unverified { Text("A fresh comparable reading is missing. Reopen the source to verify the port.").foregroundColor(.secondary) }
            }
            if let now = net.current, let base = app.referenceFor(now) {
                ForEach(Array(changes.enumerated()), id: \.offset) { _, change in
                    HStack {
                        Text(change.field).frame(width: 145, alignment: .leading)
                        Text(change.old).foregroundColor(.secondary)
                        Image(systemName: "arrow.right").font(.caption)
                        Text(change.new).fontWeight(.semibold)
                        Spacer()
                        Text(change.origin(now)).font(.caption).foregroundColor(.secondary)
                    }.textSelection(.enabled)
                }
                let missing = now.unavailable(from: base)
                if !missing.isEmpty { Text("Unverified · " + missing.joined(separator: ", ")).foregroundColor(.secondary) }
                if changes.contains(where: { $0.field == "Ethernet media" }) {
                    let jack = now.infrastructure?.reportedSwitch.map { " on port " + $0.name } ?? ""
                    Text("Try a known-good cable" + jack + ", then check the link speed again.").fixedSize(horizontal: false, vertical: true)
                } else if changes.isEmpty && app.checkStatus == nil { Text("No differences in comparable settings.").foregroundColor(.secondary) }
            } else {
                Text("Save this setup to compare future observations on this interface.")
            }
            Button("Review hardware and security findings") { app.go(.security) }.buttonStyle(.link)
        }
    }
}

extension NetworkSnapshot.Change {
    func origin(_ reading: NetworkSnapshot) -> String {
        if key?.hasPrefix("Bonjour\u{1f}") == true { return "Bonjour" }
        if field == "LLDP neighbor" { return "LLDP" }
        return key == nil ? "macOS" : reading.infrastructure?.provider ?? "Report"
    }
}
