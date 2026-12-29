import Foundation
import DiskArbitration

/// There is no live unmount or eject entry point in this fake.
private final class StubDisks: EjectDriver {
    var attached: [Device]
    var unmountFailure: Eject.Failure?
    var ejectFailure: Eject.Failure?
    var unmounts: [UInt64] = []
    var ejects = 0

    init(_ attached: [Device]) { self.attached = attached }
    func snapshot() throws -> [Device] { attached }

    func unmount(_ id: UInt64, options: DADiskUnmountOptions, done: @escaping (Eject.Failure?) -> Void) throws {
        precondition(options == DADiskUnmountOptions(kDADiskUnmountOptionDefault))
        precondition(options & DADiskUnmountOptions(kDADiskUnmountOptionForce) == 0)
        precondition(options & DADiskUnmountOptions(kDADiskUnmountOptionWhole) == 0)
        unmounts.append(id)
        done(unmountFailure)
    }

    func ejectIfUnchanged(options: DADiskEjectOptions, done: @escaping (Eject.Failure?) -> Void) {
        precondition(options == DADiskEjectOptions(kDADiskEjectOptionDefault))
        ejects += 1
        done(ejectFailure)
    }

    func check(_ device: Device, failure: Eject.Failure? = nil) {
        var replies = 0
        Eject.run(device, driver: self) { result in
            replies += 1
            switch result {
            case .success: precondition(failure == nil)
            case .failure(let error): precondition(failure != nil && (error as? Eject.Failure) == failure)
            }
        }
        precondition(replies == 1)
    }
}

func testEject() throws {
    let volume = Volume(name: "Sample", filesystem: "exfat", mounted: true, capacity: 1000000,
                        free: 900000, removable: true, mediaToken: 42)
    let device = Device(token: "314", path: "01", name: "Sample key", kinds: [.storage],
                        volumes: [volume], source: "IOKit + Disk Arbitration")
    precondition(Eject.eligible(device))
    let saved = try JSONEncoder().encode(device)
    let restored = try JSONDecoder().decode(Device.self, from: saved)
    precondition(!Eject.eligible(restored) && restored.volumes[0].mediaToken == nil)
    precondition(!Eject.eligible(device.archived))
    precondition(!DeskDemo.devices(0).contains(where: Eject.eligible))

    var changed = device
    func refuse(_ edit: (inout Device) -> Void) {
        changed = device
        edit(&changed)
        let driver = StubDisks([changed])
        driver.check(device, failure: .changed)
        precondition(driver.unmounts.isEmpty && driver.ejects == 0)
    }
    refuse { $0.token = "999" }
    refuse { $0.parent = "other" }
    refuse { $0.path = "02" }
    refuse { $0.internalDevice = true }
    refuse { $0.volumes.append(volume) }
    refuse { $0.volumes[0].mounted = false }
    refuse { $0.volumes[0].removable = false }
    refuse { $0.volumes[0].name = "Different" }
    refuse { $0.volumes[0].mediaToken = 43 }
    refuse { $0.volumes[0].mediaToken = nil }
    refuse { $0.volumes[0].capacity = 999 }
    var sibling = device
    sibling.token = "543"
    sibling.volumes[0].mediaToken = 45
    for snapshot in [[], [device, device], [device, sibling]] {
        let driver = StubDisks(snapshot)
        driver.check(device, failure: .changed)
        precondition(driver.unmounts.isEmpty && driver.ejects == 0)
    }
    precondition(Eject.reason(DAReturn(kDAReturnBusy)) == .busy)
    precondition(Eject.reason((3 << 14) | EBUSY) == .busy)
    precondition(Eject.reason(DAReturn(kDAReturnNotPermitted)) == .restricted)
    for reason in [Eject.Failure.busy, .restricted, .failed] {
        let driver = StubDisks([device])
        driver.unmountFailure = reason
        driver.check(device, failure: reason)
        precondition(driver.unmounts == [42] && driver.ejects == 0)
    }
    let partial = StubDisks([device])
    partial.ejectFailure = .changed
    partial.check(device, failure: .unmounted)
    precondition(partial.unmounts == [42] && partial.ejects == 1)
    let accepted = StubDisks([device])
    accepted.attached[0].volumes[0].free = 800000
    accepted.check(device)
    precondition(accepted.unmounts == [42] && accepted.ejects == 1)
    print("PASS simulated eject, stale and ambiguous media, busy refusal and default-only options")
}
