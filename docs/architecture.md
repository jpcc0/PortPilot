# PortPilot architecture

PortPilot targets Apple Silicon and macOS 13 using SwiftUI with an AppKit application delegate, window, status item, transient popover and disk save panels. [The build scripts](build.md) compile the same sources for the app and the test executable. No package registry or web service is involved.

## Observation and comparison

1. [Inventory](../Sources/Inventory.swift) owns a utility queue, IOKit iterators and a Disk Arbitration session. It waits for a quiet interval before calling [Registry](../Sources/LiveRegistry.swift). Arrival, termination, changes to disks and manual refresh all reuse this queue. The app listens for system sleep and wake. Read [the live source notes](live.md) for the field mapping.
2. [Pilot](../Sources/Pilot.swift) accepts successful snapshots on the main queue. An error preserves the previous view and records a gap. The status item survives window closure. Entering the sample retires live observation. Returning starts a new session and reloads live history.
3. [Journal.observe](../Sources/History.swift) prepares bounded strings, matches records, records changed interfaces, availability and links, and stores stable event UUIDs. An interface belongs to its nearest accessory. Children of a hub keep their own records. No observation writes an approval.
4. [The rules](../Sources/Rules.swift) compare a selected branch with its saved snapshot. A new keyboard requires a boot keyboard triplet or appropriate HID usage. Generic HID stays generic. Three observed connections within one minute without a gap indicate a reconnect loop. The notification gate groups changes by root and suppresses findings already seen for the same connection and revision. Muting a branch suppresses its notifications.
5. The [demo](../Sources/Demo.swift) supplies synthetic snapshots and a fixed UTC clock to the same reducer. It injects two fixed UUIDs for the shared serial events. It does not persist or send system notifications. [The capture harness](../Sources/Media.swift) renders the actual SwiftUI views in native windows, presses the AppKit review button, and writes PNGs and a looping GIF using ImageIO. It never records the screen.

## Recognition and review

A continuing registry entry gets first choice of its prior record. Remaining candidates require the vendor and product descriptors and the same available serial digest. Resolution considers the upstream record, location and reported functions. A single plausible candidate can follow a port move. Competing candidates without an unambiguous route get a separate record. Duplicate identifiers make confidence ambiguous. Missing identifiers make it weak. A topology change, an ambiguous reconnect or an uncertain new session can require fresh review even when a previous record is shown.

Descriptors are claims. A copied set, including a copied serial, can be indistinguishable from the original. Consistency describes the metadata only. Approval is a stored preference for a snapshot. Saving a version copies the selected branch and retains earlier versions. Comparing a historical revision never changes which revision is active. Revocation retires applicable arrangements together to avoid falling back to an older approval. Forget removes the chosen record and references to it. Hardware still present can immediately reappear.

A port check freezes the selected branch in memory. **Label this port** becomes available after a disconnect and one matching return with a known path. A label is attached to an observed route. It cannot establish physical port identity. Multiple similar devices may need to be disconnected separately to disambiguate them.

## Local data

| Location | Purpose |
| --- | --- |
| `~/Library/Application Support/PortPilot/history-v1.json` | Atomically replaced Codable journal in a user-only directory. Contains names, descriptors, route labels, volume metadata, matching digests, observations, saved versions and travel state. It is local plaintext. |
| Login Keychain, service `com.jpcc0.PortPilot`, account `local-matching` | Random per-install key for HMAC-SHA256 of available serials. If inaccessible, PortPilot reports reduced matching and omits the digest. |
| User defaults for `com.jpcc0.PortPilot` | Local display, retention and notification preferences. |
| Memory only | Raw serial field, active registry tokens, serial paths, temporary eject binding, A/B reference and demo journal. |

The store strips dedicated serial and port fields before persistence. A device could repeat private information in its name or another descriptor. Treat local history as sensitive. If the file cannot be decoded the app works in memory and preserves the unreadable file. Retention defaults to 90 days. Pruning runs when saving, retains current records and preserves saved snapshots until forgotten or cleared. An observation gap signals that exact event timing in the gap is unknown.

Exports use their own allowlisted representations. [Incident reports](reports.md) reconstruct a historical cut, while [Blackbox v1](portpilot-events.md) maps only supported events. Preview generation uses a cancellable Swift concurrency task. The save panel writes the same preview bytes. The only optional device operation is [confirmed, revalidated Disk Arbitration eject](../Sources/Eject.swift).

## Network observation

[NetworkReview](../Sources/NetworkReview.swift) manages a separate observation session. [LocalLinks](../Sources/LocalLinks.swift) reads interface and System Configuration data off the UI thread. The local Bonjour browser is opt-in. The [network model](../Sources/NetworkModels.swift) separates service advertisements, neighbor reports and supplied switch edges. It traverses reported paths with a visited set, leaving inferred links out of the path. The [workspace](../Sources/NetworkWorkspace.swift) joins this view to hardware only through a unique BSD name. See the [network guide](network.md) for saved data, limits and the JSON format. Neither the USB journal nor the Blackbox event schema changes.
