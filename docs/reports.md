# Sharing an incident report

Choose the incident report export and select a device or **All devices**. Choose **Incident PDF** for reading or **Incident JSON** for structured analysis. The range uses UTC and includes the entire final second. **All dates** restores the full retained interval. **Latest reconnect** selects the latest completed disconnect and reconnect pair for one device.

Review the preview before saving. The app writes the exact bytes shown to the location you choose. Each report contains the observation window, metadata source, topology, comparison with the last applicable approval, evidence log, notes and limitations. The PDF and JSON draw from the same fields. The JSON names the start `fromUTC` and the first instant after the range `untilUTCExclusive`.

## Reading the evidence

- The topology uses the last retained observation by the end of the range. A disconnected row shows the last known details. An upstream alias refers to the same accessory throughout this report. A single-device selection can show a parent alias without including that parent's records.
- Approval details come from revisions available at that time. Match confidence describes the match at approval. Review is local and identifiers may be copied.
- A link value describes reported negotiation. No disk speed test runs. Missing rates appear as **Unavailable**.
- The event log includes only the selected interval. Monitor gaps can appear in a single-device report. Missing observations, permissions and retention limits can leave incomplete history.

## Redaction

The exporter chooses structured fields from an allowlist. Personal and device names, user aliases, host details, assigned event IDs, serial numbers, digests, port paths, addresses, volume names and raw descriptors stay out of the report. Report-local aliases preserve relationships. Timing and unusual combinations of device classes can still be recognizable.

Notes are withheld by default. Enabling **Include unredacted note** includes your text after control-character cleanup and a 500 Unicode scalar limit. Leave private details out. A saved report remains at your chosen location even if you later clear app history. The [Blackbox handoff](portpilot-events.md) has its own narrower schema and never includes notes.

## Investigating a change

Open **Security** for review and notice findings. **Timeline** also includes ordinary events such as an address assignment or a successful recheck. Both views start in the current environment. Select **All environments** to revisit a previous setup or **Unassigned** to find older history with no recorded location.

- Select a row to see the old and new values, supporting evidence and a next step. A separate source time tells you when the reading was taken. **Incident timeline** lets you open nearby readings, including hardware and network observations. The group spans at most 90 seconds from the first reading, within one environment and monitoring session. Changing the reference starts a new group. Unassigned legacy events without a session stand alone. Timing cannot establish a cause.
- **Filter** by source, priority, acknowledgement, bookmark or time range. The final minute is included. Search covers local notes and evidence. Select an event and bookmark it to find it later. Use **Save note** to keep a private annotation.
- **Acknowledge** marks an observation as reviewed. **Reopen** reverses that choice. **Snooze** pauses alerts for the same finding and environment. The accessory menu can mute a device in the active environment for an hour. None of these actions approves a connection or removes evidence.
- Under **Alerts**, choose whether the active environment may notify you. The app also needs notifications enabled in Settings and permission from macOS. **Expected maintenance** records changes with a maintenance label and silences alerts here for the selected interval. Use **End maintenance** to resume early. Expiry does not replay older alerts.
- A missing reading cannot verify a repair. A restored value needs a comparable observation for the approved reference. An explicit **Check again** adds a separate result to the timeline. Look for a fresh report before attributing a change to a particular switch or cable.

## Timeline and Security reports

Select the share button for the filtered list, or **Report this incident** for all the nearby events shown in the selected incident, including informational events outside the list filters. Confirm the preview before saving the PDF or JSON. Both formats use the same chronological rows. Security filters can omit rechecks. Use the incident report or Timeline to include them. No report goes to a controller or companion app.

The JSON marker is `portpilot.incident.v3`. This opt-in format includes a summary, simulation flag, limitations and an array of rows. Each row includes UTC time, category, priority, report-local group and subject aliases, a change label, before and after values, generalized source, confidence, maintenance, bookmark and acknowledgement flags. When known, it includes the source observation time and the result of a recheck. Selected speed and state labels remain readable. Other values receive aliases. The report excludes raw names, notes, paths, addresses, identifiers and free-form evidence. An unrecognized title becomes a category description. Repeated aliases only have meaning within the same report.

This report is separate from the hardware report and **Export for Blackbox**. Blackbox receives only the v1 accessory events in [the handoff contract](portpilot-events.md).

## Local history

PortPilot retains the casebook under the original `incidents-v1.json` filename for upgrades. The first successful save writes a version 2 envelope and a `.recovery` copy of that revision in the same private directory. Both contain local observations and can include identifying details. They are not redacted exports. Ongoing saves use one background queue. Newer snapshots can replace queued ones before encoding. Each file is written atomically, with the recovery copy staged before the primary. PortPilot waits for queued writes when switching to a sample or quitting. If saving fails, correct the storage problem before trying the sample again. If decoding the primary document fails, PortPilot tries the recovery copy. A newer, unsupported format cannot trigger a downgrade. If neither copy can be read, PortPilot keeps new incident observations in memory. Copy the originals before troubleshooting storage or permissions.

Changing an approval leaves earlier observations unchanged. Removing an environment version can leave its raw history accessible in **All environments**. Retention applies to incident events and marks. Clearing local history removes both casebook copies. Files exported elsewhere remain until you delete them.

**Topology → Export** creates an independent SVG. Names and port information are excluded by default. The drawing still reveals the shapes of branches, the kinds of device and the selected path. [Diagram privacy](topology.md)
