import Foundation

func testWorkflow() throws {
    let model = Pilot()
    model.start(demonstration: true, temporary: true)
    let sampleLabels = model.journal.labels
    let original = model.selected!.id
    model.present(.approve)
    model.draft = "Desk\u{202e}dock"
    model.confirm(.approve)
    precondition(model.step == 10 && model.revision?.name == "Desk dock")
    let initial = model.revision!.id
    model.toggleTravel()
    model.advance()
    precondition(model.step == 30 && model.revision?.id == initial)
    model.reviewLater()
    model.toggleTravel()
    precondition(model.message?.contains("Travel summary") == true)
    precondition(model.journal.revisions.count == 1)
    model.select(model.journal.live.first { $0.device.kinds.contains(.serial) })
    model.beginCheck()
    model.advance()
    precondition(model.unplugged && model.selected?.connected == false)
    model.advance()
    precondition(model.replugged == model.selection && model.selected?.connected == true)
    model.present(.port)
    model.draft = "Workbench port"
    model.confirm(.port)
    model.present(.alias)
    model.draft = "Console"
    model.confirm(.alias)
    for term in ["console", "workbench", "Coastline", "usbserial", "0x1044", "serial"] {
        model.search = term
        precondition(model.filtered.contains { $0.id == model.selection })
    }
    model.select(model.journal.record(original))
    model.present(.approve)
    model.confirm(.approve)
    precondition(model.journal.revisions.count == 2 && model.changes.isEmpty)
    let dir = URL(fileURLWithPath: ".build").appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let store = LocalStore(url: dir.appendingPathComponent("test.json"))
    try store.write(model.journal)
    let decoded = try store.read()
    precondition(decoded.events.map(\.id) == model.journal.events.map(\.id))
    precondition(decoded.records.allSatisfy { $0.device.ports.isEmpty && $0.device.token.isEmpty })
    precondition(decoded.record(original)?.connected == true)
    precondition(decoded.revisions.count == 2 && decoded.approved(original))
    model.sample()
    precondition(model.step == 0 && model.journal.labels == sampleLabels && model.journal.revisions.isEmpty)
    print("PASS workflow, search, A/B replug, travel summary, isolation and disk round trip")
}
