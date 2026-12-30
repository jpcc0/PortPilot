import SwiftUI

final class ProviderPosition: ObservableObject {
    @Published var tab = 0
    @Published var search = ""
    @Published var page = 0

    func reset() {
        if tab != 0 { tab = 0 }
        if !search.isEmpty { search = "" }
        if page != 0 { page = 0 }
    }
}

struct ProviderPreview: View {
    let inventory: ProviderInventory
    @ObservedObject var position: ProviderPosition
    let close: (() -> Void)?
    let applied: Bool?
    let detail: ((String) -> Void)?
    let link: LinkState?
    let open: (Bool, ProviderInventory.Target?) -> Void
    @State private var confirm: Bool

    init(inventory: ProviderInventory, position: ProviderPosition, link: LinkState?, confirmed: Bool = false,
         current: Bool = false, close: (() -> Void)? = nil,
         detail: ((String) -> Void)? = nil, open: @escaping (Bool, ProviderInventory.Target?) -> Void) {
        self.inventory = inventory
        self.position = position
        self.link = link
        self.close = close
        self.detail = detail
        applied = current ? confirmed : nil
        self.open = open
        _confirm = State(initialValue: confirmed)
    }
    private var tab: Int { position.tab }
    private var search: String { position.search }
    private var page: Int { position.page }
    private let pageSize = 12

    private struct Row {
        var title: String
        var detail: String
        var side: String
        var target: ProviderInventory.Target
    }

    private var rows: [Row] {
        let names = Dictionary(uniqueKeysWithValues: inventory.devices.map { ($0.id, $0.name) })
        let values: [Row]
        if tab == 1 {
            values = inventory.ports.map { item in
                Row(title: names[item.device] ?? "Device", detail: item.summary, side: "Port " + item.name, target: .init(id: item.device))
            }
        } else if tab == 2 {
            values = inventory.links.map { edge in
                let source = (names[edge.a] ?? "Device") + " · " + edge.portA
                let destination = (names[edge.b] ?? "Device") + " · " + edge.portB
                return Row(title: source, detail: destination, side: edge.evidence == "lldp" ? "LLDP" : edge.evidence.capitalized,
                           target: .init(id: edge.b, logical: edge.evidence == "logical"))
            }
        } else {
            values = inventory.devices.map { device in
                let vlan = device.vlan.map { "VLAN " + $0 }
                let seen = inventory.lastSeen[device.id].map { "Last seen " + $0 }
                let role = ["vm": "Virtual machine", "ap": "Access point", "proxmox": "Host"][device.role] ?? device.role
                let fields = [role, device.area, device.vendor, device.model, device.firmware, vlan, device.availability, device.advisory, seen]
                return Row(title: device.name, detail: fields.compactMap { $0 }.joined(separator: " · "), side: device.ip ?? "", target: .init(id: device.id))
            }
        }
        guard !search.isEmpty else { return values }
        return values.filter { [$0.title, $0.detail, $0.side].joined(separator: " ").localizedCaseInsensitiveContains(search) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            if let link = link {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(inventory.provider ?? "Snapshot").lineLimit(1).font(.headline)
                        Text(inventory.observed.formatted(date: .abbreviated, time: .standard))
                            .monospacedDigit().foregroundColor(.secondary).font(.caption)
                    }
                    Spacer()
                    if let close = close {
                        Button("Close preview", action: close)
                            .help("Return to profile settings without reading the controller")
                    }
                    Button(applied == confirm ? "View in Topology" : "Open in Topology") { open(confirm, nil) }
                        .buttonStyle(.borderedProminent)
                        .disabled(inventory.devices.isEmpty || link.addresses.isEmpty)
                }
                if Date().timeIntervalSince(inventory.observed) > 900 {
                    Label("Historical report · Over 15 minutes old", systemImage: "clock")
                        .foregroundColor(.secondary)
                } else if let client = inventory.candidate(on: link),
                   let edge = inventory.links.first(where: { $0.b == client.id }),
                   let unit = inventory.devices.first(where: { $0.id == edge.a }) {
                    Toggle(isOn: $confirm) {
                        Text("I verified that \(client.name) (\(client.ip ?? "")) on \(unit.name) · \(edge.portA) is this Mac.")
                    }.fixedSize(horizontal: false, vertical: true)
                }
                Text(link.addresses.isEmpty ? "Choose a link with an address to open a map." :
                     (applied == confirm ? "This map is already open. Show selects a device without reading the controller again." :
                      "Open in Topology or Show adds this report to Inventory and local history. Partial reports cannot confirm removal."))
                    .font(.callout).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
            } else {
                Label("Simulated inventory", systemImage: "play.rectangle").font(.headline)
            }
            ForEach(inventory.notes, id: \.self) { note in
                Text(note).font(.callout).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Picker("Inventory", selection: $position.tab) {
                    Text("Devices \(inventory.devices.count)").tag(0)
                    Text("Ports \(inventory.ports.count)").tag(1)
                    Text("Links \(inventory.links.count)").tag(2)
                }.labelsHidden().pickerStyle(.segmented).frame(width: 314)
                TextField("Filter results", text: $position.search).textFieldStyle(.roundedBorder)
            }
            results
        }
        .onChange(of: tab) { _ in position.page = 0; position.search = "" }
        .onChange(of: search) { _ in position.page = 0 }
    }

    private var results: some View {
        let list = rows
        let last = max(0, (list.count - 1) / pageSize)
        let start = min(page, last) * pageSize
        return VStack(alignment: .leading, spacing: 9) {
            if list.isEmpty {
                Text(search.isEmpty ? "No entries reported." : "No matching results.")
                    .foregroundColor(.secondary).padding(.vertical, 10)
            } else {
                if last > 0 {
                    HStack {
                        Text("\(start + 1)–\(min(start + pageSize, list.count)) of \(list.count)").monospacedDigit()
                        Spacer()
                        Button("Previous") { position.page -= 1 }.disabled(page == 0)
                        Button("Next") { position.page += 1 }.disabled(page >= last)
                    }.controlSize(.small)
                }
                ForEach(start..<min(start + pageSize, list.count), id: \.self) { i in
                    let item = list[i]
                    Divider()
                    HStack(alignment: .firstTextBaseline) {
                        Text(item.title).fontWeight(.medium).lineLimit(2)
                        Spacer()
                        Text(item.side).font(.system(.callout, design: .monospaced)).foregroundColor(.secondary)
                        if tab == 0, let detail, inventory.adopted.contains(item.target.id) {
                            Button("Read ports") { detail(item.target.id) }.buttonStyle(.link)
                                .help("Refresh this site and request details for this device only")
                                .accessibilityLabel("Read ports for " + item.title)
                        }
                        Button { open(confirm, item.target) } label: { Label("Show", systemImage: "arrow.right.circle") }
                            .buttonStyle(.link).disabled(link?.addresses.isEmpty == true)
                            .help("Open the map in Topology and select " + item.title)
                            .accessibilityLabel("Show " + item.title + " in Topology")
                    }
                    if !item.detail.isEmpty {
                        Text(item.detail).font(.callout).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                }.textSelection(.enabled)
            }
        }
    }
}
