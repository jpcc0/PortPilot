# PortPilot architecture

PortPilot targets Apple Silicon and macOS 13 using SwiftUI with an AppKit application delegate, window, status item, transient popover and disk save panels. [The build scripts](build.md) compile the same sources for the app and the test executable. Building and running the offline tests require no package registry or external service. The [workspace menu](../Sources/Workspace.swift) switches between Devices, Network, Security, Environments and Timeline. Each uses the same application model.

## Observation and comparison

1. [Inventory](../Sources/Inventory.swift) owns a utility queue, IOKit iterators and a Disk Arbitration session. It waits for a quiet interval before calling [Registry](../Sources/LiveRegistry.swift). Arrival, termination, changes to disks and manual refresh all reuse this queue. The app listens for system sleep and wake. Read [the live source notes](live.md) for the field mapping.
2. [Pilot](../Sources/Pilot.swift) accepts successful snapshots on the main queue. An error preserves the previous view and records a gap. The status item survives window closure. Entering the sample retires live observation. Returning starts a new session and reloads live history.
3. [Journal.observe](../Sources/History.swift) prepares bounded strings, matches records, records changed interfaces, availability and links, and stores stable event UUIDs. An interface belongs to its nearest accessory. Children of a hub keep their own records. No observation writes an approval.
4. [The rules](../Sources/Rules.swift) compare a selected branch with its saved snapshot. A new keyboard requires a boot keyboard triplet or appropriate HID usage. Generic HID stays generic. Three observed connections within one minute without a gap indicate a reconnect loop. The notification gate groups changes by root and suppresses findings already seen for the same connection and revision. Muting a branch suppresses its notifications.
5. The [demo](../Sources/Demo.swift) supplies synthetic snapshots and a fixed UTC clock to the same reducer. It injects two fixed UUIDs for the shared serial events. It does not persist or send system notifications. [The capture harness](../Sources/Media.swift) renders the actual SwiftUI views in native windows, presses the AppKit review button, and writes PNGs and looping GIFs using ImageIO. It never records the screen.

## Recognition and review

A continuing registry entry gets first choice of its prior record. Remaining candidates require the vendor and product descriptors and the same available serial digest. Resolution considers the upstream record, location and reported functions. A single plausible candidate can follow a port move. Competing candidates without an unambiguous route get a separate record. Duplicate identifiers make confidence ambiguous. Missing identifiers make it weak. A topology change, an ambiguous reconnect or an uncertain new session can require fresh review even when a previous record is shown.

Descriptors are claims. A copied set, including a copied serial, can be indistinguishable from the original. Consistency describes the metadata only. Approval is a stored preference for a snapshot. Saving a version copies the selected branch and retains earlier versions. Comparing a historical revision never changes which revision is active. Revocation retires applicable arrangements together to avoid falling back to an older approval. Forget removes the chosen accessory and its references in the hardware journal. Separate incident evidence and saved environments can still contain earlier observations. Hardware still present can immediately reappear.

A port check freezes the selected branch in memory. **Label this port** becomes available after a disconnect and one matching return with a known path. A label is attached to an observed route. It cannot establish physical port identity. Multiple similar devices may need to be disconnected separately to disambiguate them.

## Network observation

[NetworkReview](../Sources/NetworkReview.swift) starts alongside live hardware monitoring. Closing the window leaves the status item and local observation running. Sleep pauses the network session. Wake, a manual refresh or a change callback requests a new snapshot. Session IDs reject late completions. Changing the selected link or its address, gateway or status clears the associated optional sources.

- [NetworkWatch](../Sources/NetworkWatch.swift) coalesces System Configuration changes for 800 ms. A 15-second timer refreshes the foreground app and provides a fallback when the watch cannot start. One additional refresh can be queued during an active read.
- [LocalLinks](../Sources/LocalLinks.swift) parses local interface state. [TelemetryConfiguration](../Sources/TelemetryConfiguration.swift) adds service order, per-family routing, address methods, DNS source, DHCP data and available local security indicators. A unique IOKit association with the same BSD name allows the hardware chain to appear in Network.
- [TelemetryCounters](../Sources/TelemetryCounters.swift) samples 64-bit local interface counters on demand. [Activity](../Sources/TelemetryView.swift) owns a 900-point in-memory series. The reducer divides byte deltas by elapsed monotonic time, restarting after a counter reset, interface replacement, configuration change, unavailable sample or gap longer than four seconds. It reads no packet payloads.
- Bonjour is opt-in. The browser requests local IPP and SMB advertisements across active interfaces. It limits pending services, resolves addresses and waits for a nonempty, complete set before comparing names. Leaving Network stops the browser. Local LLDP is a separate, explicit read of an existing agent's report. Repeated neighbor identity fields are rejected.

## Controller and map boundaries

[ProviderView](../Sources/ProviderView.swift) separates profile management, a manual read, preview and import. [ProviderAccess](../Sources/ProviderAccess.swift) keeps the exact origin and credential together in Keychain. Before the read, the stored profile must still match the displayed profile. An ephemeral HTTPS session rejects redirects and uses system certificate trust. Every API call uses GET, with credentials confined to headers. Response size, elapsed time, request count and pagination are bounded. The app does not follow URLs supplied by a response.

[Controller adapters](../Sources/ProviderControllers.swift), [Meraki](../Sources/ProviderMeraki.swift) and [system adapters](../Sources/ProviderSystems.swift) reduce allowlisted fields into [inventory](../Sources/ProviderInventory.swift). The injected exchange used by [fixture tests](../Tests/ProviderTests.swift) returns synthetic HTTP responses. Unassigned ports and last-seen timestamps stay in the preview. The Network workspace owns this in-memory preview and its filters. Switching tabs preserves them. A link change, stale observation, sample transition, closing network sources or leaving Network clears them. IDs are derived from the source scope and native identifiers so repeated reads can be compared without copying raw join keys into node IDs. Display fields may still contain private data. See [provider support](providers.md) for version and scope limits.

A controller snapshot, manual switch label or imported file produces a [PortMap](../Sources/NetworkModels.swift). The decoder enforces unique IDs, valid edge endpoints, bounded text, size limits and an observation time. Handoff validates the selected interface and address. A controller may describe devices on a different network. A client assignment is linked to this Mac only after a unique eligible match and explicit confirmation. Historical maps remain available for inspection. Current snapshots omit their infrastructure and attachment.

[AtlasGraph](../Sources/AtlasGraph.swift) combines the local interface and hardware chain with supplied nodes, optional LLDP evidence and logical routes. Optional accessory branches include only connected hardware with an observed route back to the Mac. [AtlasLayout](../Sources/AtlasLayout.swift) builds a cycle-safe spanning forest. Observed and reported connections have priority, followed by manual and logical relationships, then inferences. Redundant links remain available for drawing. Isolated stations get their own layout. Inferred edges never qualify for a highlighted path. Manual and logical paths carry separate labels. Only reported controller and LLDP edges qualify for the saved attachment. See the [network guide](network.md) for controls and schema.

## Incidents and environments

[Casebook](../Sources/Incidents.swift) combines hardware events with deduplicated findings, network observations, infrastructure changes and saved environment events. The live application compares fresh evidence with prior observations and the latest saved baseline for that interface. A repeated active finding is suppressed until it clears. [Security and Timeline](../Sources/IncidentRoom.swift) share evidence and review marks. Security filters out informational events. Acknowledgment changes review state without approving a device or altering the network.

[Environments](../Sources/PlaceRoom.swift) saves a versioned snapshot of current accessories and the selected network. A potential match requires two or more matching factors and a unique leading candidate among the latest versions by name. Possible factors are gateway, DNS with matching scope, reported attachment and a consistently recognized accessory. Suggestions do not modify approvals. The sample uses the same comparison code with synthetic times, network scenarios and traffic.

## Local data

The three JSON files below live under `~/Library/Application Support/PortPilot/`. They are plaintext in a user-only directory. Writers use atomic replacement and set file permissions to `0600`. When a journal cannot be decoded, its original file is preserved and the affected observations can continue in memory.

| Location | Contents |
| --- | --- |
| `history-v1.json` | Accessory descriptors, aliases, route labels, volume metadata, matching digests, observations, saved versions and travel state. |
| `networks-v1.json` | Explicit network baselines, including any available infrastructure, advertised service names and LLDP summary. |
| `incidents-v1.json` | Automatic incident evidence and recent per-interface snapshots. This can include addresses, DNS, reported device names, switch maps, service names, private notes, review marks and saved environments. |
| Login Keychain, service `com.jpcc0.PortPilot`, account `local-matching` | Per-install key for HMAC-SHA256 of available accessory serials. Inaccessible keys disable serial matching. |
| Keychain, service `com.jpcc0.PortPilot.inventory.v1` | One non-syncing credential and profile per configured provider. Removal is separate from deleting history. |
| User defaults for `com.jpcc0.PortPilot` | Display, retention and notification preferences. |
| Memory only | Dedicated raw serial fields, active registry tokens, serial paths, eject binding, A/B reference, sample journal, traffic series, masked MAC display, DHCP lease details and raw API responses. |

The hardware archive omits dedicated serial and serial-port fields. A descriptor or user label can repeat private information. Treat all local journals as sensitive. Observation retention defaults to 90 days. Pruning runs on save and preserves saved reference versions. The latest observations may be recorded again after deletion. An observation gap means exact event timing within that interval is unknown.

## Exports and device operations

Each export has its own field policy. [Hardware incident reports](reports.md) reconstruct a historical cut. [Blackbox v1](portpilot-events.md) keeps its separate supported event set and IDs. [TimelineReport](../Sources/TimelineReport.swift) creates a redacted incident representation for JSON and PDF. It uses per-report aliases for subjects and most values and excludes user notes. Timestamps can still correlate activity. [Topology SVG](../Sources/AtlasExport.swift) redraws visible branches with role labels by default. Even redacted diagrams reveal structure.

[Confirmed Disk Arbitration eject](../Sources/Eject.swift) revalidates the selected hardware before attempting an unmount. Controller adapters perform no remote configuration changes.
