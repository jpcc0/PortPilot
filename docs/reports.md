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

## Timeline and Security reports

The **Report** button in Timeline or Security takes the currently filtered entries. A Timeline date filter includes the selected final minute. The PDF and JSON preview the same ordered observations. Saving uses the selected local file and format. Nothing is sent to a controller or companion app.

The JSON document has the marker `portpilot.incident.v2`, a simulation flag, limitations and an array of rows. Each row includes UTC time, category, priority, a report-local subject, change label, previous and current aliases, a generalized source and the bookmark and acknowledgement flags. Selected speed and state values survive redaction. Private notes, raw names, IPs, identifiers and free-form evidence stay off the report. Unrecognized titles use a generic category description. Repeated aliases are meaningful within one export only.

This report is separate from the hardware report and from **Export for Blackbox**. Blackbox still receives only the v1 accessory events specified in [the handoff contract](portpilot-events.md).

**Topology → Export** creates an independent SVG. Names and port information are excluded by default. The drawing still reveals the shapes of branches, the kinds of device and the selected path. [Diagram privacy](topology.md)
