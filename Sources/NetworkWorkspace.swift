import SwiftUI

struct NetworkWorkspace: View {
    @ObservedObject var app: Pilot
    @ObservedObject var state: NetworkReview
    @State private var naming = false
    @State private var removing = false
    @State private var draft = ""
    @State private var expected: NetworkSnapshot?

    private var chain: [String] {
        let records = app.journal.live
        let matches = records.filter { $0.device.networks.contains(state.selection) }
        guard matches.count == 1, let adapter = matches.first else { return [] }
        var result = [adapter.name]
        var visited: Set<UUID> = [adapter.id]
        var parent = adapter.parent
        while let id = parent, visited.insert(id).inserted, let record = app.journal.record(id) {
            result.insert(record.name, at: 0)
            parent = record.parent
        }
        return result
    }
    var body: some View {
        VStack(spacing: 0) {
            toolbar
            Divider()
            if let issue = state.issue {
                HStack {
                    Label(issue, systemImage: "info.circle").fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button("Dismiss") { state.issue = nil }
                }.padding(10).background(amber.opacity(0.08))
            }
            HStack(spacing: 0) {
                sidebar.frame(width: 208)
                Divider()
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        if let selected = state.selected {
                            if state.page == .map {
                                overview(selected)
                                if let map = state.inventory {
                                    SwitchDetail(state: state, map: map)
                                } else {
                                    noMap
                                }
                            } else if state.page == .services { services }
                            else { changes }
                        } else {
                            Text(state.busy ? "Reading network configuration…" : "No link available")
                                .font(.title2.bold())
                            Text("Connect Ethernet or enable Wi-Fi and refresh.").foregroundColor(.secondary)
                        }
                    }.padding(20).frame(maxWidth: .infinity, alignment: .leading)
                }.id(state.page).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            Divider()
            footer
        }.background(panel).ignoresSafeArea()
        .alert("Save network baseline", isPresented: $naming) {
            TextField("Desk network", text: $draft)
            Button("Cancel", role: .cancel) {}
            Button("Save") {
                guard let before = expected, let now = state.current,
                      before.link == now.link, before.services == now.services,
                      before.neighbor == now.neighbor, before.attachment == now.attachment else {
                    state.issue = "Connection changed while saving. Review the current details first."
                    return
                }
                state.approve(draft)
            }
        } message: {
            Text(state.sample ? "Simulated data stays in memory." : "The selected address, gateway, DNS, optional port evidence and observed service names will be saved locally in plain text.")
        }
        .alert("Delete the selected network baseline?", isPresented: $removing) {
            Button("Cancel", role: .cancel) {}
            Button("Delete", role: .destructive) { state.forget() }
        }
    }
    private var toolbar: some View {
        HStack(spacing: 12) {
            Button { app.closeNetwork() } label: { Label("Devices", systemImage: "chevron.left") }
                .buttonStyle(.plain).keyboardShortcut("3")
            Divider().frame(height: 18)
            Text("Network").font(.system(size: 15, weight: .semibold))
            Spacer()
            Picker("Section", selection: $state.page) {
                ForEach(NetworkPage.allCases, id: \.rawValue) { p in Text(p.rawValue).tag(p) }
            }.labelsHidden().pickerStyle(.segmented).frame(width: 278)
            Spacer()
            Button {
                expected = state.current
                draft = state.sample ? "Studio network" : ""
                naming = true
            } label: { Label("Save baseline", systemImage: "bookmark") }
                .disabled(state.current == nil).keyboardShortcut("s")
        }.padding(.leading, 82).padding(.trailing, 18).frame(height: 52).background(surface)
    }
    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("This Mac").font(.headline).padding(.horizontal, 8)
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(state.rows) { item in
                        Button { state.select(item.id) } label: {
                            HStack(spacing: 9) {
                                Image(systemName: item.kind == "Wi-Fi" ? "wifi" : (item.kind == "Tunnel" ? "lock.shield" : "cable.connector"))
                                    .foregroundColor(item.id == state.selection ? Color.blue : .secondary)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(item.id + "  ·  " + item.kind).lineLimit(1).fontWeight(.medium)
                                    Text(item.address).font(.system(size: 11, design: .monospaced)).lineLimit(1).truncationMode(.middle)
                                    if item.primary { Text("Primary interface").font(.caption).foregroundColor(.secondary) }
                                }
                                Spacer(minLength: 0)
                            }.padding(9).contentShape(Rectangle())
                            .background(item.id == state.selection ? Color.blue.opacity(0.15) : Color.clear, in: RoundedRectangle(cornerRadius: 8))
                        }.buttonStyle(.plain)
                    }
                }
            }
            Divider()
            Text("Saved networks").font(.headline).padding(.horizontal, 8)
            if state.baselines.isEmpty {
                Text("Save a known connection to compare it later.").font(.callout).foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true).padding(.horizontal, 8)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 3) {
                        ForEach(Array(state.baselines.reversed())) { entry in
                            Button {
                                state.baselineID = entry.id
                                state.page = .changes
                            } label: {
                                HStack {
                                    Image(systemName: state.baselineID == entry.id ? "bookmark.fill" : "bookmark")
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(entry.name).lineLimit(1)
                                        Text(entry.date.formatted(date: .abbreviated, time: .shortened))
                                            .font(.caption).foregroundColor(.secondary)
                                    }
                                    Spacer(minLength: 0)
                                }.padding(7).contentShape(Rectangle())
                            }.buttonStyle(.plain)
                        }
                    }
                }.frame(maxHeight: 152)
            }
        }.padding(11).background(surface)
    }
    private func value(_ label: String, _ content: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(label).foregroundColor(.secondary).frame(width: 112, alignment: .leading)
            Text(content.isEmpty ? "Unavailable" : content).font(.system(.body, design: .monospaced))
                .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
        }
    }
    private func overview(_ link: LinkState) -> some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack {
                Text(link.kind + " · " + link.id).font(.title2.bold())
                Spacer()
                Text(link.status).fontWeight(.medium)
                if !link.media.isEmpty { Text(link.media).monospacedDigit().foregroundColor(.blue) }
            }
            let route = ["This Mac"] + chain + [link.id]
            Text(route.joined(separator: "   →   ")).foregroundColor(.secondary)
            Divider()
            value("IP / prefix", link.addresses.joined(separator: "   "))
            value("Gateway", link.gateways.joined(separator: "   "))
            value(link.dnsScope + " DNS", link.dns.joined(separator: "   "))
            if let ad = state.neighbor {
                value("LLDP report", ad.summary)
                if !ad.description.isEmpty { Text(ad.description).foregroundColor(.secondary).font(.callout) }
            }
            if !state.sample {
                HStack {
                    Button("Read local LLDP") { state.readNotice() }
                        .help("Read an existing lldpd neighbor report with lldpcli")
                    Button("Open switch map…") { state.openReport() }
                    if state.inventory != nil { Button("Reload map") { state.openReport(reload: true) } }
                }
            }
        }
    }
    private var noMap: some View {
        VStack(alignment: .leading, spacing: 9) {
            Divider()
            Label("Switch ports", systemImage: "point.3.connected.trianglepath.dotted").font(.headline)
            Text("Open an administrator-provided PortPilot map to see port assignments and upstream links. An IP address alone cannot place a device on a specific port.")
                .foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
            Button("View advertised services") { state.page = .services }.buttonStyle(.link)
        }
    }
    private var services: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Advertised services").font(.title2.bold())
                Spacer()
                if !state.sample {
                    Button(state.browsing ? "Stop browsing" : "Browse with Bonjour") { state.setBrowsing(!state.browsing) }
                        .disabled(state.stale)
                }
            }
            Text("Printers and file shares advertised on active local interfaces. A service can appear more than once or share a device with other services. These results do not establish physical connections.")
                .foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
            Text(state.adText).font(.callout.weight(.medium))
            ForEach(state.ads) { ad in
                Divider()
                HStack(spacing: 10) {
                    Image(systemName: ad.kind == "Printer" ? "printer" : "externaldrive.connected.to.line.below")
                        .foregroundColor(.blue).frame(width: 28)
                    VStack(alignment: .leading) {
                        Text(ad.name).fontWeight(.medium)
                        Text(ad.kind).font(.caption).foregroundColor(.secondary)
                    }
                    Spacer()
                    Text(ad.ip.isEmpty ? "Address unavailable" : ad.ip)
                        .font(.system(.body, design: .monospaced)).textSelection(.enabled)
                }
            }
            if !state.sample { Text("Browsing is optional and can request Local Network access. Only use it on a network you are allowed to review.").font(.callout).foregroundColor(.secondary) }
        }
    }
    private var changes: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Compare connections").font(.title2.bold())
            if let old = state.baseline, let now = state.current {
                HStack {
                    Text(old.name + " · " + old.link.id).font(.headline)
                    Spacer()
                    Button("Delete baseline…") { removing = true }
                }
                let missing = now.unavailable(from: old)
                if !missing.isEmpty {
                    Text("Not comparable in this observation — " + missing.joined(separator: ", "))
                        .foregroundColor(amber).fixedSize(horizontal: false, vertical: true)
                }
                let fields = now.changes(from: old)
                if fields.isEmpty { Label("No differences in comparable fields", systemImage: "equal.circle") }
                else {
                    HStack {
                        Text("Property").frame(width: 147, alignment: .leading)
                        Text("Saved").frame(maxWidth: .infinity, alignment: .leading)
                        Text("Current").frame(maxWidth: .infinity, alignment: .leading)
                    }.font(.caption.weight(.semibold)).foregroundColor(.secondary)
                    ForEach(Array(fields.enumerated()), id: \.offset) { _, change in
                        Divider()
                        HStack(alignment: .firstTextBaseline) {
                            Text(change.field).frame(width: 147, alignment: .leading)
                            Text(change.old).foregroundColor(.secondary).frame(maxWidth: .infinity, alignment: .leading)
                            Text(change.new).fontWeight(.medium).foregroundColor(amber).frame(maxWidth: .infinity, alignment: .leading)
                        }.fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                    }
                }
                Divider()
                Text("A changed address may come from DHCP or a VPN. A missing advertisement may reflect sleep or permission settings. Confirm unexpected changes before saving a new baseline.")
                    .foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
            } else {
                Text("Select a saved network on the left or save an initial baseline. Your USB approvals are independent.").foregroundColor(.secondary)
            }
        }
    }
    private var footer: some View {
        HStack(spacing: 12) {
            if state.sample {
                Label("Simulated network", systemImage: "play.rectangle.fill").foregroundColor(.blue)
                Spacer()
                Button("Exit sample") { app.live() }
                if state.baseline == nil {
                    Button("Save sample baseline") { state.approve("Studio network") }.buttonStyle(.borderedProminent)
                } else {
                    Button(state.changed ? "Restore sample" : "Simulate changes") { state.example(!state.changed); state.page = .changes }
                        .buttonStyle(.borderedProminent)
                }
            } else {
                Button { state.refresh() } label: { Image(systemName: "arrow.clockwise") }
                    .help("Refresh Mac settings").keyboardShortcut("r").disabled(state.busy)
                if let time = state.observed {
                    Text((state.stale ? "Last known · " : "Mac updated · ") + time.formatted(date: .omitted, time: .standard))
                        .foregroundColor(.secondary)
                }
                Spacer()
                Button("Try sample network") { app.sample(); app.openNetwork() }
            }
        }.padding(.horizontal, 16).frame(height: 43).background(surface)
    }
}

private struct SwitchDetail: View {
    @ObservedObject var state: NetworkReview
    let map: PortMap
    private func glyph(_ role: String) -> String {
        switch role {
        case "router": return "wifi.router"
        case "switch": return "server.rack"
        case "storage": return "externaldrive"
        case "printer": return "printer"
        case "computer": return "laptopcomputer"
        default: return "network"
        }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Divider()
            HStack {
                Text("Switch map").font(.title3.bold())
                Spacer()
                if state.mapOld { Text("Historical snapshot").foregroundColor(amber) }
                Text(map.observed).font(.caption).foregroundColor(.secondary)
            }
            if let item = map.node(state.focus) {
                HStack {
                    Image(systemName: glyph(item.role)).foregroundColor(.blue)
                    Picker("Device", selection: $state.focus) {
                        ForEach(map.nodes) { node in Text(node.name).tag(node.id) }
                    }.labelsHidden().frame(maxWidth: 205)
                    Text([item.vendor, item.model, item.ip].compactMap { $0 }.joined(separator: " · "))
                        .lineLimit(2).foregroundColor(.secondary).textSelection(.enabled)
                    Spacer()
                    Button("Home") { state.focus = map.entry }.disabled(state.focus == map.entry)
                }
                let route = map.path(to: item.id).compactMap { map.node($0)?.name }
                Text(route.isEmpty ? "No reported path from this Mac" : route.joined(separator: "   →   "))
                    .font(.callout).foregroundColor(.secondary)
                let rows = map.links(at: item.id)
                if rows.isEmpty { Text("No ports reported.").foregroundColor(.secondary) }
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(rows.enumerated()), id: \.offset) { _, edge in
                        if let id = edge.neighbor(of: item.id), let peer = map.node(id) {
                            Divider()
                            Button { state.focus = id } label: {
                                HStack(spacing: 10) {
                                    Text(edge.port(item.id)).font(.system(.body, design: .monospaced)).frame(width: 56, alignment: .leading)
                                    Image(systemName: glyph(peer.role)).frame(width: 18).foregroundColor(.blue)
                                    Text(peer.name).fontWeight(.medium).lineLimit(1)
                                    Text("· " + edge.port(id)).foregroundColor(.secondary).lineLimit(1)
                                    Spacer(minLength: 2)
                                    Text(peer.ip ?? "—").monospacedDigit().lineLimit(1)
                                    Text(edge.evidence == "lldp" ? "LLDP" : edge.evidence.capitalized)
                                        .font(.caption.weight(.medium)).foregroundColor(edge.evidence == "inferred" ? amber : Color.secondary)
                                        .frame(width: 68, alignment: .trailing)
                                    Image(systemName: "chevron.right").foregroundColor(.secondary).font(.caption)
                                }.padding(.vertical, 10).contentShape(Rectangle())
                            }.buttonStyle(.plain).help("Open " + peer.name + " · port " + edge.port(id))
                        }
                    }
                }
                Text("Select a port to follow its link. The path uses only reported edges. The map is a snapshot, not a live reachability test.")
                    .font(.caption).foregroundColor(.secondary)
            }
        }
    }
}
