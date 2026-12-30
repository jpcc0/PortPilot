import Foundation
import SystemConfiguration

/// Dynamic-store callbacks contain keys, never network traffic. Coalesce DHCP and
/// link events on the main queue. Snapshot collection happens on a utility queue.
final class NetworkWatch {
    private var store: SCDynamicStore?
    private var pending: DispatchWorkItem?
    private var burstStart: DispatchTime?
    private var update: (() -> Void)?
    var active: Bool { store != nil }

    // System Configuration owns this context while callbacks may still arrive.
    // An old delivery cannot keep the owner alive or target a replacement store.
    private final class Context {
        weak var owner: NetworkWatch?
        init(_ owner: NetworkWatch) { self.owner = owner }
    }

    func start(_ update: @escaping () -> Void) {
        #if TESTING
        LiveAccess.check()
        #endif
        stop()
        let target = Context(self)
        var context = SCDynamicStoreContext(version: 0, info: Unmanaged.passUnretained(target).toOpaque(),
                                            retain: { ptr in
            _ = Unmanaged<Context>.fromOpaque(ptr).retain()
            return ptr
        }, release: { ptr in
            Unmanaged<Context>.fromOpaque(ptr).release()
        }, copyDescription: nil)
        let session = withExtendedLifetime(target) {
            SCDynamicStoreCreate(nil, "PortPilot.LinkChanges" as CFString, { source, _, ptr in
                guard let ptr = ptr,
                      let owner = Unmanaged<Context>.fromOpaque(ptr).takeUnretainedValue().owner,
                      owner.store === source else { return }
                owner.schedule()
            }, &context)
        }
        let patterns = ["State:/Network/Global/(IPv4|IPv6|DNS)$",
                        "State:/Network/Interface/[^/]+/(Link|IPv4|IPv6)$",
                        "State:/Network/Service/[^/]+/(DNS|IPv4|IPv6|VPN|IPSec|DHCP)$",
                        "Setup:/Network/Service/[^/]+/(Interface|IPv4|IPv6)$",
                        "Setup:/Network/Global/IPv4$"]
        guard let ref = session, SCDynamicStoreSetNotificationKeys(ref, nil, patterns as CFArray),
              SCDynamicStoreSetDispatchQueue(ref, .main) else { return }
        self.update = update
        store = ref
    }
    func schedule() {
        guard let source = store else { return }
        pending?.cancel()
        let now = DispatchTime.now()
        let start = burstStart ?? now
        burstStart = start
        let work = DispatchWorkItem { [weak self] in
            guard let self = self, self.store === source else { return }
            self.pending = nil
            self.burstStart = nil
            self.update?()
        }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: min(start + .seconds(2), now + .milliseconds(800)), execute: work)
    }
    func stop() {
        pending?.cancel()
        pending = nil
        burstStart = nil
        update = nil
        let previous = store
        store = nil
        if let previous = previous { SCDynamicStoreSetDispatchQueue(previous, nil) }
    }
    deinit { stop() }
}

enum Scenario: String, CaseIterable {
    case slowMove = "Move to 14 at 100 Mb/s"
    case suite = "All network changes", speed = "Ethernet slows", gateway = "Gateway changes", dns = "DNS changes"
    case port = "Switch port moves", vlan = "VLAN changes", offline = "Access point offline"
    case service = "Printer stops advertising", normal = "Restore network"
}
