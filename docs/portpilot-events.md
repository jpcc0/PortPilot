# PortPilot events v1

Export for Blackbox saves a file that you can inspect or hand to another tool. Both apps work on their own. No companion, shared database, upload or account is required. The export is a copy and PortPilot never watches the destination.

## Save the sample

1. Run `./scripts/demo`. Advance the Desk dock through the serial adapter disconnect and reconnect.
2. Choose **Export for Blackbox**. Set **Devices** to **Serial adapter** and click **Latest reconnect**. You can also set **From** to January 15, 2026 at 12:00:42 UTC and **Through** to 12:00:45 UTC that day. Both endpoint seconds are included.
3. Verify the two events in **File preview**. Click **Save a Copy…** and keep the suggested filename `portpilot.events.ndjson`.

The result matches the [shared fixture](../Tests/Fixtures/portpilot.events.ndjson) byte for byte.

```json
{"v":1,"id":"0dc0ffbb-4dcd-403a-b4f9-9528a0641861","utc":"2026-01-15T12:00:42.000Z","source":"portpilot","event":"disconnected","device":"device-01","classes":["serial"]}
{"v":1,"id":"7c29c847-e827-44e0-9616-70e6aa29017d","utc":"2026-01-15T12:00:45.000Z","source":"portpilot","event":"connected","device":"device-01","classes":["serial"]}
```

## File contract

The file is UTF-8 newline-delimited JSON. Each nonblank line holds one object. PortPilot writes a line feed after every event. Consumers should treat object key order as insignificant.

| Key | Value |
| --- | --- |
| `v` | Integer `1` |
| `id` | UUID string assigned when the observation is recorded. Re-exporting a saved event preserves this ID. |
| `utc` | UTC timestamp in the form `YYYY-MM-DDTHH:mm:ss.sssZ` |
| `source` | Literal string `portpilot` |
| `event` | `connected`, `disconnected` or `interfaces_changed` |
| `device` | Opaque alias such as `device-01`, assigned in order of first appearance within the export |
| `classes` | Sorted unique array drawn from `audio`, `camera`, `hid`, `hub`, `network`, `other`, `serial` and `storage` |

A disconnect includes the last observed class set. Unclassified devices use `other`. A keyboard-capable interface belongs to `hid`. Seeing `hid` alone does not establish keyboard capability. Changes to a link rate, approval, location or label do not generate separate handoff events.

A device alias is meaningful only within one file. Use event UUIDs to recognize repeated observations across files. The file intentionally omits device-supplied labels, user aliases, serial numbers, OS identifiers, host details, locations, port paths, volume names, addresses and usernames. The precise event times, IDs and combination of classes may still correlate activity across exports. Review the preview before sharing. Use an [incident report](reports.md) for richer context.
