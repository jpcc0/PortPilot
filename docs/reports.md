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
