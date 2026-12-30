import Foundation

enum HardwareRefreshTests {
    static func run() throws {
        // Use a monotonic clock for settling. Repeated events must not move the
        // first promised deadline out indefinitely.
        let start = DispatchTime(uptimeNanoseconds: 10_000_000_000)
        var batch = InventoryBatch(at: start)
        precondition(batch.due == start + .milliseconds(600))
        batch.noteEvent(at: start + .milliseconds(500))
        precondition(batch.due == start + .milliseconds(1_100))
        for index in 6...20 { batch.noteEvent(at: start + .milliseconds(100 * index)) }
        precondition(batch.due == start + .seconds(2))

        LiveAccess.allow(false)
        defer { LiveAccess.allow(true) }
        let began = DispatchSemaphore(value: 0)
        let release = DispatchSemaphore(value: 0)
        var attempt = 0
        let inventory = Inventory(readFixture: {
            precondition(!Thread.isMainThread)
            attempt += 1
            switch attempt {
            case 1:
                began.signal()
                precondition(release.wait(timeout: .now() + 5) == .success)
            case 3: throw InventoryError.disk
            case 4: throw InventoryError.interrupted
            default: break
            }
            return [Device(token: String(attempt), path: "Sample", name: "Test dock")]
        })
        defer { inventory.stop() }
        var results = [String]()
        func waitForResult(_ count: Int) {
            let deadline = Date().addingTimeInterval(5)
            while results.count < count && Date() < deadline {
                RunLoop.main.run(until: Date().addingTimeInterval(0.01))
            }
            precondition(results.count == count)
        }
        inventory.start { result in
            precondition(Thread.isMainThread)
            switch result {
            case .success(let devices): results.append(devices.first?.token ?? "empty")
            case .failure(InventoryError.disk): results.append("unavailable")
            case .failure: preconditionFailure("An interrupted read should settle before failing")
            }
        }
        precondition(began.wait(timeout: .now() + 5) == .success)
        inventory.pause()
        inventory.refresh() // A periodic tick during sleep must not wake the reader.
        inventory.resume()
        inventory.resume()
        release.signal()
        waitForResult(1)
        precondition(results == ["2"], "A pre-sleep result replaced the new observation")
        guard let observed = inventory.observed else { preconditionFailure("Missing capture time") }
        for _ in 0..<100 { inventory.refresh() }
        waitForResult(2)
        precondition(results == ["2", "unavailable"] && inventory.observed == observed)
        inventory.refresh()
        waitForResult(3)
        precondition(results == ["2", "unavailable", "5"] && inventory.observed != observed)
        inventory.stop()
        inventory.resume()
        precondition(inventory.observed == nil && inventory.observerCount == 0)
        print("PASS hardware quiet period, bounded bursts, sleep cancellation, failed read and recovery")
    }
}
