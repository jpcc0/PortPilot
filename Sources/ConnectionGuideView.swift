import SwiftUI

extension ConnectionRoom {
    func review(_ guide: ConnectionGuide) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Divider()
            HStack(spacing: 12) {
                Text(guide.reference == nil ? "No comparable reference" : "Saved → Current")
                    .font(.headline).accessibilityAddTraits(.isHeader)
                Spacer()
                Button("Timeline") { app.go(.timeline) }.buttonStyle(.link)
                if offerFix {
                    checkButton(guide)
                    Button("Simulate fix") { toggleLab() }.buttonStyle(.borderedProminent)
                } else if guide.step == .otherInterface || (!app.demo && guide.sourceNeeded != nil) {
                    checkButton(guide)
                } else {
                    checkButton(guide).buttonStyle(.borderedProminent)
                }
            }
            comparison(guide, compact: false)
            progress(guide)
            nextCheck(guide)
            if offerFix {
                Text("Simulate fix restores the original lab connection. Move to port 14 repeats the slowdown.")
                    .font(.callout).foregroundColor(.secondary)
            } else if !app.demo {
                Text(guide.step == .checked(.changed) ?
                     "Try one change at a time. Note the original setting so you can restore it after checking." :
                     "Check again reads this Mac only. Open a source yourself to update its report.")
                    .font(.callout).foregroundColor(.secondary)
            }
            if guide.step == .otherInterface, let saved = net.baseline?.link.id {
                HStack {
                    if net.rows.contains(where: { $0.id == saved }) {
                        Button("Inspect " + saved) { net.select(saved) }.buttonStyle(.borderedProminent)
                        Button("Saved versions") { app.go(.places) }
                    } else {
                        Button("Saved versions") { app.go(.places) }.buttonStyle(.borderedProminent)
                    }
                }
            } else if !app.demo, let source = guide.sourceNeeded {
                sourceAction(source, guide).buttonStyle(.borderedProminent)
            }
            DisclosureGroup("Reading details") {
                evidence(guide).padding(.vertical, 6)
            }
        }
    }

    private func checkButton(_ guide: ConnectionGuide) -> some View {
        Button(net.busy ? "Checking…" : "Check again") { app.checkAgain() }
            .disabled(net.busy).keyboardShortcut("r").focused($focus, equals: .check)
            .accessibilityHint(app.demo ? "Repeat the simulated readings" : "Refresh local readings on " + guide.snapshot.link.id)
    }

    @ViewBuilder private func progress(_ guide: ConnectionGuide) -> some View {
        if case .checked(let status) = guide.step {
            let verified = status == .matching || status == .recovered
            HStack {
                Label(status.rawValue, systemImage: verified ? "checkmark.circle" : "info.circle")
                    .fontWeight(.semibold).foregroundColor(verified ? .primary : amber)
                if let check = guide.lastCheck, check.outcome == status {
                    Text((app.demo ? "Sample check · " : "Local check · ") + app.stamp(check.date)).foregroundColor(.secondary)
                }
            }.accessibilityElement(children: .combine)
        } else if let check = guide.lastCheck, let outcome = check.outcome {
            Text("Last check · " + outcome.rawValue + " · " + app.stamp(check.date))
                .font(.callout).foregroundColor(.secondary)
        }
        if !guide.missing.isEmpty {
            Text((guide.step == .checked(.unverified) ? "Still needed · " : "Unverified · ") + guide.missing.joined(separator: ", "))
                .fixedSize(horizontal: false, vertical: true)
        }
        if guide.step == .checked(.changed) && !app.demo && guide.move != nil {
            Text("The local check did not update the reported port.").foregroundColor(.secondary)
        }
    }

    func nextCheck(_ guide: ConnectionGuide) -> some View {
        Group {
            if guide.step == .checked(.recovered) || guide.step == .checked(.matching) {
                Text(guide.nextCheck)
            } else {
                Label(guide.nextCheck, systemImage: "arrow.right.circle")
            }
        }.fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private func sourceAction(_ source: NetworkSnapshot.Change.Source, _ guide: ConnectionGuide) -> some View {
        switch source {
        case .report:
            if net.canReload { Button("Reload map") { net.openReport(reload: true) } }
            else if guide.reference?.infrastructure?.provider == "Imported report" {
                Button("Import report…") { net.openReport() }
            } else { Button("Controller…") { app.openPage(.providers) } }
        case .lldp: Button("Read local LLDP") { net.readNotice() }
        case .bonjour: Button("Services") { app.openPage(.services) }
        case .local: EmptyView()
        }
    }

    @ViewBuilder func comparison(_ guide: ConnectionGuide, compact: Bool) -> some View {
        let rows = guide.changes
        if !rows.isEmpty {
            let count = guide.slowdown != nil && guide.move != nil ? 2 : 1
            let shown = rows.prefix(compact ? count : 3)
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(shown.enumerated()), id: \.offset) { _, change in
                    changeRow(change, guide)
                }
                if rows.count > shown.count {
                    if compact {
                        Text("\(rows.count - shown.count) more in Review changes").font(.callout).foregroundColor(.secondary)
                    } else {
                        DisclosureGroup("More changes (\(rows.count - shown.count))") {
                            LazyVStack(spacing: 6) {
                                ForEach(Array(rows.dropFirst(shown.count).enumerated()), id: \.offset) { _, change in
                                    changeRow(change, guide)
                                }
                            }
                        }
                    }
                }
            }
        } else if compact, let row = guide.hardware.first {
            changeRow(row, guide, hardware: true)
        } else if !compact && guide.reference != nil {
            let link = guide.snapshot.link
            let port = guide.snapshot.attachment.map { " · " + $0 } ?? ""
            let speed = link.media.isEmpty ? "" : " · " + link.media
            Text("Observed on " + link.id + speed + port).fontWeight(.medium).monospacedDigit()
        }
    }

    private func changeRow(_ change: NetworkSnapshot.Change, _ guide: ConnectionGuide, hardware: Bool = false) -> some View {
        let source = hardware ? "Devices" : change.origin(guide.snapshot)
        let observed = hardware ? app.hardwareDate : change.observed(guide.snapshot)
        let pair = change.old + " → " + change.new
        let value = !hardware && change.field == "Reported switch port" ? guide.portChange ?? pair : pair
        return HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(change.field).foregroundColor(.secondary).frame(width: 144, alignment: .leading)
            Text(value).fontWeight(.medium).monospacedDigit()
            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: 2) {
                Text(source)
                if let observed, observed != guide.snapshot.linkDate {
                    Text(app.stamp(observed)).monospacedDigit()
                }
            }.font(.callout).foregroundColor(.secondary)
        }.fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(change.field + ", saved " + change.old + ", current " + change.new + ", source " + source)
            .accessibilityValue(observed.map(app.stamp) ?? "Time unavailable")
    }

    private func evidence(_ guide: ConnectionGuide) -> some View {
        let now = guide.snapshot
        let old = guide.reference
        return VStack(alignment: .leading, spacing: 8) {
            Text(app.environmentName + " · " + now.link.id).fontWeight(.medium)
            evidenceRow("macOS", old?.linkDate ?? old?.date, now.linkDate)
            if now.infrastructure != nil || old?.infrastructure != nil {
                evidenceRow(now.infrastructure?.provider ?? old?.infrastructure?.provider ?? "Report",
                            old?.infrastructure?.date, now.infrastructure?.date)
            }
            if now.neighbor != nil || old?.neighbor != nil {
                evidenceRow("LLDP", old?.neighborDate, now.neighborDate)
            }
            if now.services != nil || old?.services != nil {
                evidenceRow("Bonjour", old?.servicesDate, now.servicesDate)
            }
            Button("Review hardware and security findings") { app.go(.security) }.buttonStyle(.link)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func evidenceRow(_ name: String, _ old: Date?, _ current: Date?) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(name).frame(width: 126, alignment: .leading)
            Text((old.map(app.stamp) ?? "Unavailable") + " → " + (current.map(app.stamp) ?? "Unavailable"))
                .monospacedDigit().foregroundColor(.secondary)
        }.font(.callout).accessibilityElement(children: .combine)
    }
}
