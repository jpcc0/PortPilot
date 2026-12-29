import Foundation
import PDFKit

func testExports() throws {
    let journal = DeskDemo.completed()
    let serial = journal.records.first { $0.device.kinds == [.serial] }!
    let single = ExportScope(journal, selection: serial.id)
    let pair = single.latestReconnect(journal)!
    precondition(pair.from == DeskDemo.clock(42) && pair.through == DeskDemo.clock(45))
    let fixture = try Data(contentsOf: URL(fileURLWithPath: "Tests/Fixtures/portpilot.events.ndjson"))
    let exported = try BlackboxEvent.data(pair.blackbox(journal))
    precondition(exported == fixture)
    let decoded = try fixture.split(separator: 0x0A).map { try JSONDecoder().decode(BlackboxEvent.self, from: Data($0)) }
    let roundTrip = try BlackboxEvent.data(decoded)
    precondition(decoded == pair.blackbox(journal) && roundTrip == fixture)

    let full = ExportScope(journal, selection: nil)
    let events = full.blackbox(journal)
    precondition(Set(events.map(\.device)) == Set(["device-01", "device-02", "device-03", "device-04"]))
    precondition(events.filter { $0.classes == [.serial] }.map(\.device) == ["device-04", "device-04", "device-04"])
    precondition(events.first { $0.event == .interfaces_changed }?.classes == [.hid, .hub])
    precondition(events.allSatisfy { $0.classes == Set($0.classes).sorted() })
    precondition(Set(events.map(\.id)).count == events.count)
    let reloaded = try JSONDecoder().decode(Journal.self, from: JSONEncoder().encode(journal))
    precondition(full.blackbox(reloaded) == events)
    for line in try BlackboxEvent.data(events).split(separator: 0x0A) {
        let object = try JSONSerialization.jsonObject(with: Data(line)) as! [String: Any]
        precondition(Set(object.keys) == Set(["v", "id", "source", "utc", "event", "device", "classes"]))
    }

    let report = IncidentReport(journal, scope: full, demo: true)
    let json = try report.json()
    let text = String(decoding: json, as: UTF8.self)
    precondition(report.topology.count == 4 && report.notes == "Withheld")
    precondition(report.topology.contains { $0.observed?.keyboard == true && $0.approved?.keyboard == false })
    precondition(report.topology.contains { $0.observed?.negotiatedLink == "480 Mb/s" && $0.approved?.negotiatedLink == "5 Gb/s" })
    precondition(!text.contains(serial.id.uuidString) && !text.contains("/dev/") && !text.contains("Studio"))
    var early = full
    early.through = DeskDemo.clock(20)
    let historical = IncidentReport(journal, scope: early, demo: true)
    precondition(!historical.topology.contains { $0.observed?.keyboard == true })
    precondition(historical.topology.filter { $0.observed?.upstream == "device-01" }.count == 3)

    let secret = "PrivateHost"
    let hostile = "/Users/\(secret)/\u{202e}\n\(secret)"
    let device = Device(token: secret, controller: hostile, path: hostile, name: hostile, vendor: hostile,
                        serial: secret, digest: secret, kinds: [.storage], interfaces: [secret], link: hostile,
                        volumes: [Volume(name: secret, mounted: true, removable: true)], ports: [hostile],
                        networks: [secret], source: hostile)
    var unsafe = Journal()
    unsafe.observe([device], at: DeskDemo.start)
    unsafe.records[0].alias = hostile
    unsafe.approve(unsafe.records[0].id, name: hostile, at: DeskDemo.clock(1))
    for index in 2...90 {
        unsafe.events.append(Event(utc: DeskDemo.clock(index), action: .updated, recordID: unsafe.records[0].id,
                                   device: device, detail: secret))
    }
    let range = ExportScope(unsafe, selection: nil)
    let sanitized = IncidentReport(unsafe, scope: range, demo: false, notes: "Investigate\u{202e}\nsoon")
    let ndjson = try BlackboxEvent.data(range.blackbox(unsafe))
    let safeJSON = try sanitized.json()
    let pdf = try sanitized.pdf()
    let document = PDFDocument(data: pdf)!
    precondition(document.pageCount > 1)
    precondition(document.documentAttributes?[PDFDocumentAttribute.producerAttribute] == nil)
    precondition(pdf.range(of: Data("Quartz PDFContext".utf8)) == nil)
    let body = document.string!
    precondition(body.contains("Investigate soon") && body.contains("12:01:30.000Z"))
    for content in [body, String(decoding: ndjson, as: UTF8.self), String(decoding: safeJSON, as: UTF8.self)] {
        precondition(!content.contains(secret) && !content.contains("/Users/") && !content.contains("\u{202e}"))
    }
    print("PASS exact Blackbox round trip, stable aliases and event IDs, historical redaction and multipage PDF")
}
