import SwiftUI

private extension ProviderKind {
    var instructions: String {
        switch self {
        case .unifi: return "UniFi OS console • Site devices, clients and the first eight devices’ ports and uplinks."
        case .meraki: return "Dashboard • Network devices and recent clients. Include a switch serial for ports, LLDP, PoE and traffic."
        case .mikrotik: return "RouterOS 7 • Ethernet, bridge PVIDs, PoE and available LLDP reports. Use a dedicated REST reader."
        case .omada: return "Omada Open API • Site devices and clients. Use the interface access origin and an existing credential."
        case .aruba: return "Classic Central • Switches and connected wired clients. Include a switch serial for port details."
        case .proxmox: return "Proxmox VE • Cluster nodes, virtual machines and containers. Use an audit-only API token."
        case .tailscale: return "Tailscale API • Devices in the token’s tailnet. Use a devices:core:read access token."
        }
    }

    var credentialLabel: String {
        switch self {
        case .unifi, .meraki: return "API key"
        case .mikrotik: return "Password"
        case .proxmox: return "Token secret"
        default: return "Access token"
        }
    }

    var originExample: String {
        switch self {
        case .omada: return "https://controller.example.com:8043"
        case .aruba: return "https://eu-apigw.central.arubanetworks.com"
        case .proxmox: return "https://cluster.example.com:8006"
        default: return "https://controller.example.com"
        }
    }
}

// Owned by the Network workspace so that inspecting a map does not require another read.
// No profile, endpoint, response body or credential is held here.
final class ProviderPreviewStore: ObservableObject {
    struct Snapshot {
        let kind: ProviderKind
        let anchor: String
        let status: String
        let inventory: ProviderInventory
        var applied: PortMap?
        var confirmed = false
    }

    @Published var snapshot: Snapshot?
    let position = ProviderPosition()

    func clear() {
        if snapshot != nil { snapshot = nil }
        position.reset()
    }
}

struct ProviderView: View {
    @ObservedObject var network: NetworkReview
    @ObservedObject var preview: ProviderPreviewStore
    @State private var profile: ProviderProfile

    init(network: NetworkReview, preview: ProviderPreviewStore = ProviderPreviewStore()) {
        self.network = network
        self.preview = preview
        _profile = State(initialValue: ProviderProfile(preview.snapshot?.kind ?? .unifi))
    }
    @State private var saved: ProviderProfile?
    @State private var secret = ""
    @State private var errorText = ""
    @State private var operation: Task<Void, Never>?
    @State private var requestID = UUID()
    @State private var reading = false
    @State private var confirmSave = false
    @State private var confirmForget = false
    @State private var editing = true

    private var kind: ProviderKind { profile.kind }
    private var ready: Bool { saved == profile && secret.isEmpty }
    private var unavailable: Bool { network.stale || network.selected == nil || network.sample }

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack {
                Text("Controller inventory").font(.title2.bold())
                Spacer()
                if !network.sample {
                    Picker("Provider", selection: Binding(get: { kind }, set: { value in
                        reset()
                        profile = ProviderProfile(value)
                    })) {
                        ForEach(ProviderKind.allCases, id: \.self) { item in Text(item.rawValue).tag(item) }
                    }.labelsHidden().frame(width: 180).disabled(operation != nil)
                }
            }
            if network.sample {
                Label("Sample mode keeps Keychain and controller access off.", systemImage: "lock.shield")
                if let map = network.inventory {
                    let data = ProviderInventory.sample(map)
                    ProviderPreview(inventory: data, position: preview.position, link: nil) { _, target in
                        show(data.destination(in: map, kind: nil, requested: target))
                    }
                }
            } else if let item = preview.snapshot, item.kind == kind, let link = network.selected,
                      link.anchor == item.anchor, link.status == item.status, !unavailable {
                let current = item.applied != nil && network.inventory == item.applied
                ProviderPreview(inventory: item.inventory, position: preview.position, link: link, confirmed: item.confirmed,
                                current: current, close: { preview.clear(); errorText = "" }) { confirm, target in
                    open(item, link: link, confirm: confirm, target: target)
                }
            } else {
                Text(kind.instructions).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
                setup.disabled(operation != nil)
                controls
            }
            if !errorText.isEmpty {
                Label(errorText, systemImage: "exclamationmark.triangle")
                    .foregroundColor(.orange).fixedSize(horizontal: false, vertical: true)
            }
        }
        .onChange(of: profile) { _ in
            secret = ""
            preview.clear()
            errorText = ""
        }
        .onChange(of: network.selected?.anchor) { _ in reset() }
        .onChange(of: network.selected?.status) { _ in reset() }
        .onChange(of: network.sample) { _ in reset() }
        .onChange(of: network.stale) { if $0 { reset() } }
        .onDisappear { reset(keepingPreview: true) }
        .alert("Save \(kind.rawValue) to Keychain?", isPresented: $confirmSave) {
            Button("Cancel", role: .cancel) {}
            Button("Save") { save() }
        } message: {
            Text("This replaces any saved \(kind.rawValue) profile on this Mac. No request will be sent.")
        }
        .alert("Forget \(kind.rawValue)?", isPresented: $confirmForget) {
            Button("Cancel", role: .cancel) {}
            Button("Forget", role: .destructive) { forget() }
        } message: {
            Text("This removes its profile and credential from Keychain. Existing maps and baselines are unchanged.")
        }
    }

    private var setup: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label(ready ? "Profile in Keychain" : "Read-only profile", systemImage: ready ? "lock.fill" : "key")
                    .font(.headline)
                Spacer()
                if ready {
                    Button(editing ? "Done" : "Edit") { editing.toggle() }.buttonStyle(.link)
                    Button("Forget…") { confirmForget = true }.buttonStyle(.link)
                } else {
                    Button("Load from Keychain") { load() }.buttonStyle(.link)
                }
            }
            if !editing && ready {
                Text([profile.origin, profile.scope, profile.detail].filter { !$0.isEmpty }.joined(separator: "  ·  "))
                    .font(.system(.callout, design: .monospaced)).textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                input("HTTPS origin") {
                    if kind == .meraki {
                        Picker("Regional API", selection: $profile.origin) {
                            ForEach(ProviderProfile.merakiHosts, id: \.self) { host in
                                Text("https://" + host).tag("https://" + host)
                            }
                        }.labelsHidden()
                    } else if kind == .tailscale {
                        Text(profile.origin).font(.system(.body, design: .monospaced)).textSelection(.enabled)
                    } else {
                        TextField(kind.originExample, text: $profile.origin)
                    }
                }
                switch kind {
                case .unifi: input("Site ID") { TextField("Site UUID", text: $profile.scope) }
                case .meraki:
                    input("Network ID") { TextField("Network ID", text: $profile.scope) }
                    switchSerial
                case .aruba: switchSerial
                case .omada:
                    input("Omada ID") { TextField("Controller ID", text: $profile.scope) }
                    input("Site ID") { TextField("Site ID", text: $profile.detail) }
                    input("Credential") {
                        Picker("Credential", selection: $profile.omadaAPIKey) {
                            Text("Access token").tag(false)
                            Text("API key").tag(true)
                        }.labelsHidden().pickerStyle(.segmented).frame(width: 210)
                    }
                case .mikrotik: input("Username") { TextField("REST reader", text: $profile.scope) }
                case .proxmox: input("Token ID") { TextField("user@realm!token", text: $profile.scope) }
                case .tailscale: EmptyView()
                }
                input(kind == .omada && profile.omadaAPIKey ? "API key" : kind.credentialLabel) {
                    SecureField(ready ? "Saved in Keychain" : "Read-only credential", text: $secret)
                    Button("Save to Keychain…") { confirmSave = true }.disabled(secret.isEmpty)
                }
            }
        }
        .padding(14).background(.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 10))
    }

    private var switchSerial: some View {
        input("Switch serial") { TextField("Optional · include this switch’s ports", text: $profile.detail) }
    }

    private func input<V: View>(_ label: String, @ViewBuilder field: () -> V) -> some View {
        HStack(spacing: 9) {
            Text(label).frame(width: 110, alignment: .leading).foregroundColor(.secondary)
            field()
            Spacer(minLength: 0)
        }.textFieldStyle(.roundedBorder)
    }

    private var controls: some View {
        HStack(spacing: 12) {
            if operation != nil {
                ProgressView().controlSize(.small)
                if reading { Button("Cancel") { operation?.cancel() } }
            } else {
                Button { fetch() } label: { Label("Read inventory", systemImage: "arrow.down.circle") }
                    .buttonStyle(.borderedProminent).disabled(!ready || unavailable)
            }
            Text("Use only with authorization. Requests run on demand, with no automatic refresh.")
                .font(.callout).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func show(_ target: ProviderInventory.Target) {
        network.logicalTopology = target.logical == true
        network.focus = target.id
        network.page = .map
    }

    private func open(_ item: ProviderPreviewStore.Snapshot, link: LinkState, confirm: Bool,
                      target: ProviderInventory.Target?) {
        guard !unavailable, network.selected?.anchor == item.anchor, network.selected?.status == item.status else {
            reset()
            return
        }
        do {
            let map = try item.inventory.map(on: link, confirmClient: confirm)
            if network.inventory != map {
                guard network.acceptController(map, anchor: item.anchor) else { throw ProviderIssue.changed }
            }
            preview.snapshot?.confirmed = confirm
            preview.snapshot?.applied = map
            show(item.inventory.destination(in: map, kind: item.kind, requested: target))
        } catch {
            errorText = "Could not open this snapshot. Check its limits and the selected interface."
        }
    }

    private func reset(keepingPreview: Bool = false) {
        requestID = UUID()
        operation?.cancel()
        operation = nil
        reading = false
        if !keepingPreview { preview.clear() }
        secret = ""
        saved = nil
        errorText = ""
        editing = true
    }

    private func run(_ work: @escaping @MainActor () async throws -> Void) {
        guard operation == nil, !network.sample else { return }
        errorText = ""
        preview.clear()
        let id = UUID()
        requestID = id
        operation = Task { @MainActor in
            do {
                try Task.checkCancellation()
                try await work()
            } catch {
                if !Task.isCancelled {
                    errorText = (error as? ProviderIssue ?? .transport).message
                }
            }
            guard requestID == id else { return }
            operation = nil
            reading = false
        }
    }

    private func load() {
        let type = kind
        run {
            let credential = try await ProviderKeychain.load(type)
            try Task.checkCancellation()
            _ = try credential.profile.validated()
            saved = credential.profile
            profile = credential.profile
            secret = ""
            editing = false
        }
    }

    private func save() {
        run {
            let credential = try ProviderCredential(profile: profile, secret: secret)
            try await ProviderKeychain.save(credential)
            try Task.checkCancellation()
            saved = profile
            secret = ""
            editing = false
        }
    }

    private func forget() {
        let type = kind
        run {
            try await ProviderKeychain.forget(type)
            try Task.checkCancellation()
            saved = nil
            secret = ""
            profile = ProviderProfile(type)
            editing = true
        }
    }

    private func fetch() {
        guard ready, !unavailable, let link = network.selected else { return }
        reading = true
        run {
            let data = try await ProviderReader.fetch(profile)
            try Task.checkCancellation()
            guard network.selected?.anchor == link.anchor, !unavailable else { throw ProviderIssue.changed }
            preview.snapshot = .init(kind: kind, anchor: link.anchor, status: link.status, inventory: data)
            editing = false
        }
    }
}
