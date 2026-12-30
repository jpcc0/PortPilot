import SwiftUI

/// A hardware path requires exactly one IOKit association with this BSD name.
struct InterfaceHardware {
    var path = [String]()
    var vendor: String?
    var usb: String?

    init(_ link: LinkState, journal: Journal, stale: Bool) {
        vendor = link.manufacturer
        guard !stale else { return }
        let chain = AtlasGraph.accessories(journal.records, for: link.id)
        guard let adapter = chain.last else { return }
        if adapter.device.transport.hasPrefix("USB") { usb = adapter.device.link }
        if vendor == nil && !adapter.device.vendor.isEmpty { vendor = adapter.device.vendor }
        path = chain.map(\.name)
    }
}

private struct InspectorLine: View {
    let name: String
    let value: String?
    init(_ name: String, _ value: String?) {
        self.name = name
        self.value = value?.isEmpty == true ? nil : value
    }
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(name).foregroundColor(.secondary).frame(width: 145, alignment: .leading)
            Text(value ?? "Unavailable").monospacedDigit().textSelection(.enabled)
                .foregroundColor(value == nil ? .secondary : .primary)
                .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
        }.accessibilityElement(children: .combine)
    }
}

private struct InspectorColumns<Left: View, Right: View>: View {
    @ViewBuilder var left: () -> Left
    @ViewBuilder var right: () -> Right

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 18) {
                VStack(alignment: .leading, spacing: 11, content: left)
                    .frame(minWidth: 320, idealWidth: 320, maxWidth: .infinity, alignment: .topLeading)
                Divider()
                VStack(alignment: .leading, spacing: 11, content: right)
                    .frame(minWidth: 320, idealWidth: 320, maxWidth: .infinity, alignment: .topLeading)
            }.fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 11) {
                left()
                Divider()
                right()
            }
        }
    }
}

struct InterfaceInspector: View {
    @ObservedObject var app: Pilot
    @ObservedObject var network: NetworkReview

    var body: some View {
        if let link = network.selected {
            let hardware = InterfaceHardware(link, journal: app.journal, stale: network.stale || app.problem != nil || app.loading)
            VStack(alignment: .leading, spacing: 11) {
                HStack {
                    Text(link.kind + " · " + link.id).font(.title2.bold())
                    Spacer()
                    Text(network.stale ? "Last known · " + link.status : link.status)
                        .fontWeight(.medium).foregroundColor(.secondary)
                }
                if !hardware.path.isEmpty {
                    Text((["This Mac"] + hardware.path + [link.id]).joined(separator: "  →  "))
                        .foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Divider()
                InspectorColumns {
                    Text("Interface details").font(.headline)
                    physical(link, hardware)
                    Divider()
                    Text("Local security settings").font(.headline)
                    if link.kind == "Wi-Fi" { InspectorLine("Wi-Fi security", link.wifiSecurity) }
                    InspectorLine("Mac firewall", link.firewall)
                    Text("These settings describe this Mac. They cannot verify a network’s identity or security.")
                        .font(.callout).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
                } right: {
                    routing(link)
                }
            }
        }
    }

    @ViewBuilder private func physical(_ link: LinkState, _ hardware: InterfaceHardware) -> some View {
        InspectorLine("Manufacturer", hardware.vendor)
        InspectorLine("MAC · masked", link.maskedMAC)
        if hardware.usb != nil || link.kind == "Ethernet" { InspectorLine("USB link", hardware.usb) }
        if link.kind == "Ethernet" || !link.media.isEmpty {
            InspectorLine("Ethernet link", link.media)
            InspectorLine("Duplex", link.duplex)
        }
        InspectorLine("MTU", link.mtu.map { "\($0) bytes" })
        InspectorLine("Service order", link.serviceOrder.map { "#\($0) in macOS" })
        InspectorLine("Primary route", link.primaryRoute ?? (link.primary ? "Primary interface" : nil))
        if link.kind == "Tunnel" || link.vpn != nil {
            InspectorLine("VPN service", link.vpn ?? "Unconfirmed tunnel")
        }
    }

    @ViewBuilder private func routing(_ link: LinkState) -> some View {
        Text("Addressing and routing").font(.headline)
        addresses(link, v6: false)
        addresses(link, v6: true)
        InspectorLine("Default gateway", link.defaultGateways?.joined(separator: "   "))
        let others = link.gateways.filter { !(link.defaultGateways ?? []).contains($0) }
        if !others.isEmpty { InspectorLine("Service router", others.joined(separator: "   ")) }
        InspectorLine(link.dnsScope == "Interface" ? "Interface DNS" : "System DNS", link.dns.joined(separator: "   "))
        if link.dnsScope == "System" && !link.dns.isEmpty {
            Text("macOS supplied system DNS as a fallback. Split DNS can use other resolvers.")
                .font(.callout).foregroundColor(.secondary)
        }
        if link.ipv4Method == "DHCP" || link.lease != nil {
            InspectorLine("DHCP server", link.lease?.server)
            InspectorLine("Lease start", link.lease?.start?.formatted(date: .abbreviated, time: .shortened))
            InspectorLine("Lease expiry", link.lease?.expiration?.formatted(date: .abbreviated, time: .shortened))
        }
    }

    @ViewBuilder private func addresses(_ link: LinkState, v6: Bool) -> some View {
        let items = link.addresses.filter { $0.contains(":") == v6 }
        let family = v6 ? "IPv6" : "IPv4"
        let method = v6 ? link.ipv6Method : link.ipv4Method
        if let method = method { InspectorLine(family + " configuration", method) }
        if items.isEmpty { InspectorLine(family, nil) }
        ForEach(Array(items.enumerated()), id: \.offset) { _, address in
            InspectorLine(family + " / prefix", address)
            InspectorLine(family + " mask", LocalLinks.mask(for: address))
        }
    }
}

struct TelemetryView: View {
    @ObservedObject var app: Pilot
    @ObservedObject var network: NetworkReview

    var body: some View {
        ActivityView(app: app, network: network, recorder: app.replay)
    }
}

private struct ActivityView: View {
    @ObservedObject var app: Pilot
    @ObservedObject var network: NetworkReview
    @ObservedObject var recorder: ReplayBuffer

    var body: some View {
        if let track = recorder.track {
            ReplayView(recorder: recorder, track: track, sample: network.sample)
        } else if let link = network.selected {
            let hardware = InterfaceHardware(link, journal: app.journal, stale: network.stale || app.problem != nil || app.loading)
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Button {
                        recorder.start(app, link: link)
                    } label: {
                        Label(network.sample ? "Try replay" : "Enable replay", systemImage: "clock.arrow.circlepath")
                    }.disabled(network.stale || link.status == "Inactive")
                    Text(network.sample ? "Replay the last 15 minutes of simulated activity." :
                        "Keep up to 15 minutes of rates and events from now on, even with the window closed. In memory only.")
                        .foregroundColor(.secondary).font(.callout).fixedSize(horizontal: false, vertical: true)
                }
                Divider()
                TrafficMonitor(link: link, usb: hardware.usb, sample: network.sample, stale: network.stale, visible: app.showingWindow)
                    .id([link.anchor, link.kind, link.status, link.media, String(network.sample)])
            }
        }
    }
}

private struct TrafficMonitor: View {
    let link: LinkState
    let usb: String?
    let sample: Bool
    let stale: Bool
    let visible: Bool
    @State private var history = TrafficHistory()
    @State private var unavailable = false
    @State private var foreground = NSApp?.isActive ?? false
    @State private var paused = false
    @State private var retry = 0
    @State private var range = TrafficRange.minute

    private var active: Bool { !sample && !stale && visible && foreground && !paused && link.status != "Inactive" }
    private var series: TrafficHistory {
        if sample { return link.media == "100 Mb/s" ? TelemetrySample.reduced : TelemetrySample.standard }
        return history
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ViewThatFits(in: .horizontal) {
                HStack { title; Spacer(); controls }
                VStack(alignment: .leading, spacing: 8) { title; controls }
            }
            if !sample && !active {
                Label(stale ? "Waiting for current settings" : (link.status == "Inactive" ? "Link inactive" : "Sampling paused"),
                      systemImage: "pause.circle").foregroundColor(.secondary)
            } else if unavailable {
                HStack {
                    Label(series.latest?.up == false ? "Interface is down. Enable it, then retry." :
                          "Counters unavailable. Check interface access or reconnect.", systemImage: "info.circle")
                    Button("Retry") { retry += 1 }
                }
            }
            TrafficPlot(points: series.recent(range.seconds), range: range,
                        capacity: LocalLinks.capacity(link.media),
                        running: (active && !unavailable) || sample)
            Divider()
            InspectorColumns {
                capacityDetails()
            } right: {
                Text("Interface totals").font(.headline)
                totals(series.latest)
                Text("Counters can reset when an interface restarts. Queue drops and errors are local indicators. End-to-end packet loss is unavailable.")
                    .font(.callout).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in foreground = true }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willResignActiveNotification)) { _ in foreground = false }
        .task(id: active ? retry : -1) {
            guard active else { return }
            unavailable = false
            history = TrafficHistory()
            while !Task.isCancelled {
                let counters = await TelemetryCounters.sample(link.id)
                guard !Task.isCancelled else { return }
                history.ingest(counters)
                if counters?.up != true { unavailable = true; return }
                do { try await Task.sleep(nanoseconds: 1_000_000_000) } catch { return }
            }
        }
    }

    @ViewBuilder private func capacityDetails() -> some View {
        let ethernet = link.kind == "Ethernet" || !link.media.isEmpty
        Text("Link details").font(.headline)
        if ethernet || usb != nil { InspectorLine("USB link", usb) }
        if ethernet {
            InspectorLine("Ethernet link", link.media.isEmpty ? nil : [link.media, link.duplex.map { $0.lowercased() + " duplex" }]
                .compactMap { $0 }.joined(separator: " · "))
        } else { InspectorLine("Interface type", link.kind) }
        if link.status == "Active" {
            InspectorLine("Observed active", series.observed.map { Duration.seconds($0).formatted(.time(pattern: .hourMinuteSecond)) })
        }
        InspectorLine("Last configuration", series.latest?.configured.map { ActivityClock.stamp($0, sample: sample, includeDate: true) })
        Text("Throughput comes from local byte counters. " + (ethernet ? "USB and Ethernet negotiate separately. " : "") +
             "The last configuration change can predate the current connection.")
            .font(.callout).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
    }

    private var title: some View {
        Text("Activity · " + link.id).font(.title2.bold()).fixedSize()
    }
    private var controls: some View {
        HStack(spacing: 10) {
            Picker("Time range", selection: $range) {
                ForEach(TrafficRange.allCases, id: \.self) { option in Text(option.rawValue).tag(option) }
            }.labelsHidden().pickerStyle(.segmented).fixedSize()
            if !sample {
                Button { paused.toggle() } label: { Image(systemName: paused ? "play.fill" : "pause.fill") }
                    .help(paused ? "Start a new observation" : "Pause this observation")
                    .accessibilityLabel(paused ? "Resume sampling" : "Pause sampling")
                    .disabled(stale || link.status == "Inactive")
            }
        }
    }
    private func totals(_ counters: TelemetryCounters?) -> some View {
        Grid(alignment: .trailing, horizontalSpacing: 14, verticalSpacing: 7) {
            GridRow {
                Text("Counter").gridColumnAlignment(.leading).foregroundColor(.secondary)
                Text("Received").frame(maxWidth: .infinity, alignment: .trailing)
                Text("Sent").frame(maxWidth: .infinity, alignment: .trailing)
            }.font(.callout.weight(.medium))
            total("Bytes", counters?.received, counters?.sent)
            total("Packets", counters?.packetsIn, counters?.packetsOut)
            total("Errors", counters?.errorsIn, counters?.errorsOut)
            total("Queue drops", counters?.dropsIn, counters?.dropsOut)
        }.monospacedDigit().textSelection(.enabled)
    }
    private func total(_ label: String, _ received: UInt64?, _ sent: UInt64?) -> some View {
        GridRow {
            Text(label).foregroundColor(.secondary)
            Text(received?.formatted() ?? "—")
            Text(sent?.formatted() ?? "—")
        }
    }
}
