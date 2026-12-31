# PortPilot architecture

PortPilot 1.6.0 uses SwiftUI for the shared window and AppKit for the application lifecycle, status item, transient popover, menus and save panels. The [build scripts](build.md) invoke `swiftc` directly for Apple Silicon with a macOS 13 deployment target. The app uses system frameworks and has no package dependencies.

```mermaid
flowchart LR
    Profiler[Thunderbolt and USB4 report] --> Ports[Host port comparison]
    Ports --> UI
    USB[IOKit and Disk Arbitration] --> Journal[Hardware journal]
    Mac[Local configuration] --> Link[Network review]
    Extra[Optional reports and APIs] --> Link
    Journal --> Pilot
    Link --> Pilot
    Pilot --> Context[Environment and reference]
    Context --> Cases[Casebook]
    Pilot --> UI[Window and menu bar]
    Cases --> UI
    Cases --> Reports[Redacted timeline export]
    Journal --> Handoff[Blackbox v1]
    Counters[Aggregate counters] --> Activity[Activity and optional replay]
    Activity --> UI
```

[The window](../Sources/Window.swift) hosts a split view. [The sidebar](../Sources/Navigation.swift) keeps Connection, Changes, Devices, Thunderbolt and Inventory accessible. The active environment and reference date stay in view. [The menu bar](../Sources/Controls.swift) summarizes the first default interface, its observation time and negotiated link, a scoped change and grouped accessories. Route details list the addresses for all primary routes. The default interface can differ from the link selected for inspection. Closing the window leaves the local monitor running.

[Go to…](../Sources/QuickFind.swift) searches a fixed list of destinations locally. Opening a destination preserves the usual consent checks. [Appearance](../Sources/Appearance.swift) stores the live color and material choices in app preferences. Samples and temporary sessions use memory only. AppKit applies color to inheriting windows. [SwiftUI](../Sources/AppearanceViews.swift) decorates controls and selected rows without replacing their content. System accessibility settings and SDK support determine the effective material.

## Refresh and expiry

[LoginItem](../Sources/LoginItem.swift) checks the installed app and reads the status of the main login item from macOS. The OS controls consent. [Monitoring](../Sources/Monitoring.swift) gives the window and menu bar one local update schedule. A single five-second timer in common run-loop modes checks expiry and whether an interval has elapsed. Only due intervals trigger periodic local reads. Settings offers 15 seconds, 30 seconds (default), 1 minute or 5 minutes. Events can trigger earlier reads. Returning to the window or opening the popover requests a refresh if the readings are older than three seconds. Missed intervals coalesce into one check.

The app treats a failed reading as historical immediately. A reading that exceeds the selected interval plus ten seconds becomes historical at the next expiry check. Sleep suspends the schedule and retires live observers. Wake starts a new observation session. No local timer requests remote inventory, starts Bonjour browsing or calls an LLDP agent. Simulated sessions use their own clock and never start this schedule.

## Hardware

1. [Inventory](../Sources/Inventory.swift) owns IOKit iterators and a Disk Arbitration session on a serial utility queue. A batch waits for 600 ms of quiet with a two-second cap. Manual and scheduled requests share that batch. The [registry reader](../Sources/LiveRegistry.swift) distinguishes a successful null iterator (no matches) from a failed or interrupted scan. The worker retries an interrupted scan once. Only the active worker can deliver results. See [hardware sources](live.md).
2. [Journal](../Sources/History.swift) matches a continuing registry entry first. For reconnects it considers available descriptors, a keyed serial digest, upstream hardware, route and functions. A composite device keeps its interfaces. Children of a hub have separate records. Duplicate or absent identifiers reduce confidence. Copied descriptors can be indistinguishable from the original.
3. [Rules](../Sources/Rules.swift) compare a branch with an approved revision. Keyboard findings need appropriate boot-interface or HID usage metadata. Generic HID stays generic. The notification gate groups findings by root and suppresses repeats for a connection and revision. Acknowledgement, a mute and an approval have different effects.
4. Approval copies the selected branch and retains previous revisions. Revocation retires applicable arrangements together. Observing a device never grants approval. An A/B check holds the first reading in memory. The guided port label requires a disconnect and one matching return. It labels an observed route without guessing a physical location.

## Thunderbolt ports

The [workspace](../Sources/ThunderboltRoom.swift) owns the lifetime of a [session](../Sources/ThunderboltSession.swift) separate from the monitoring timer. The [reader](../Sources/ThunderboltReader.swift) runs the fixed System Information command on a serial background queue with a 12-second deadline and a 4 MiB output cap. Closing the view, switching modes or sleeping invalidates in-flight results. A failed check clears the previous suggestion. The simulator uses fixtures without querying the host.

The [parser](../Sources/Thunderbolt.swift) considers only top-level host receptacles. It sorts by the reported port ID and bus number and compares explicit limits on idle ports, preserving ties. The index in a receptacle key is local to its bus. Find a port requires two matching initial readings within one deadline. A later explicit check needs stable port and bus identifiers, exactly one idle-to-connected transition and no competing change. The [model guide](../Sources/ThunderboltGuide.swift) describes groups of sockets using Apple's model identifiers. Only confirmed labels persist in the existing journal under a separate host port key. No schema migration is needed.

## Network evidence

[NetworkWatch](../Sources/NetworkWatch.swift) coalesces System Configuration callbacks for 800 ms with a two-second cap. [NetworkReview](../Sources/NetworkReview.swift) schedules local reads off the main thread, queues up to one additional refresh during a read and rejects late results after a session change. The shared refresh schedule continues to check local configuration when the window is closed or the event watch is unavailable. Controller, neighbor and service observations retain their own ages and expire after 15 minutes even when the local interface stays current.

- [LocalLinks](../Sources/LocalLinks.swift) and [TelemetryConfiguration](../Sources/TelemetryConfiguration.swift) supply per-family routes, DNS source, service order, address methods and available link details. A unique BSD interface match can associate the local USB chain. [Activity](telemetry.md) measures traffic from aggregate counters. Optional [replay](replay.md) retains bounded segments and event markers in memory.
- Bonjour and a local LLDP report require explicit actions. Service comparison needs a complete, nonempty browse. Neighbor, service and map readings have their own timestamps. A report can expire while an interface remains active. Changing the selected link or its relevant configuration clears open sources. A dated reading remains evidence of the past.
- [Sources](../Sources/ProviderView.swift) separates configuration, read, preview and opening a map. [ProviderAccess](../Sources/ProviderAccess.swift) checks the profile and origin, uses normal TLS trust and rejects redirects. REST reads use bounded HTTPS requests. [Home Assistant](../Sources/ProviderHomeAssistant.swift) uses authenticated secure WebSocket registry lists or a sanitized file. [Kubernetes](../Sources/ProviderKubernetes.swift) reads cluster nodes and the pods in one selected namespace. See [provider capabilities and credential limits](providers.md).
- [PortMap](../Sources/NetworkModels.swift) represents stations, ports and typed edges. [ScopeComparison](../Sources/ScopeComparison.swift) compares a stable client and its interface within a compatible source scope. Reversing an edge cannot create a move. Shared, conflicting, trunk and aggregate evidence can prevent socket attribution. Inventory removal requires comparable complete reports. Partial visibility can expose a previously unseen item without proving a new connection.
- [Atlas](../Sources/AtlasGraph.swift) combines an interface, its hardware path and the open report. [Layout](../Sources/AtlasLayout.swift) builds a cycle-safe forest with separate disconnected groups. Inferences never qualify for a highlighted path. [Inventory](inventory.md) indexes dated readings from multiple sources. Explicit cross-source links preserve independent identities, approvals and histories. [Trace to port](../Sources/Trace.swift) follows reported placements and at most one confirmed association. Only a unique current switch assignment can supply the physical endpoint. Previewing a step uses its own report without replacing the active map.

## Environments, changes and recovery

[ReviewContext](../Sources/ReviewContext.swift) stores an environment identifier, session, selected versions, source readings, reference membership, record annotations and readiness rules. A saved version captures the current arrangement. The same adapter can appear in many environments. A name, address or device identifier cannot select a version automatically. A suggestion requires a unique leading environment with at least two matching factors across gateway, DNS scope and values, reported attachment and a consistently recognized accessory.

[Connection](../Sources/Connection.swift) switches between saved and current evidence. When comparing different provider inventories, the app can still compare local settings. [Readiness](../Sources/Readiness.swift) assesses individual requirements. A missing or ambiguous source can leave a check unverified.

[Casebook](../Sources/Incidents.swift) associates raw hardware events with sessions without changing their UUIDs. Network deviations stay open across missing observations. A recovery requires comparable evidence matching the selected reference. An explicit recheck records a separate result. [Incident groups](../Sources/CaseCoreGroups.swift) collect nearby observations within 90 seconds, bounded by session, environment and reference. Grouping never establishes cause. [Security and Timeline](reports.md) share bookmarks, acknowledgements and private notes.

## Local storage and deletion

Local history is plain text under `~/Library/Application Support/PortPilot/`. Files use atomic replacement and owner-only permissions. Avoid sharing these files.

| Location | Contents |
| --- | --- |
| `history-v1.json` | Hardware observations, labels, serial digests, volume metadata, revisions and Travel mode state |
| `networks-v1.json` | Explicit network baselines, potentially including service names, LLDP summaries and infrastructure |
| `incidents-v1.json` and `incidents-v1.json.recovery` | Addresses, DNS, source reports, events, names, notes, approvals, marks, environment versions and review context |
| Keychain service `com.jpcc0.PortPilot`, account `local-matching` | Per-install HMAC key for serial matching. An unavailable key disables serial matching |
| Keychain service `com.jpcc0.PortPilot.inventory.v1` | Named provider profiles and credentials. Remove them separately in Sources |
| App preferences | Display, local refresh interval, retention and notification choices |
| Memory | Raw serial fields and device handles, A/B state, masked MAC and DHCP lease details, traffic samples, replay, previews and simulated sessions |

[Pilot](../Sources/Pilot.swift) persists hardware changes when observed. Matching reads update last-seen times in memory. While the hardware stays unchanged, PortPilot checkpoints those times at most once every five minutes and saves them on normal exit. A forced exit can lose the most recent timestamp. Repeated readings never replace saved approvals.

[IncidentStore](../Sources/CaseCoreStore.swift) reads the unversioned casebook and writes a version 2 envelope under the original filename. An ordered background writer coalesces queued snapshots and atomically writes a recovery image before the primary. It drains before a data-set switch or shutdown. A malformed primary can be read from the mirror. A missing primary or unsupported future schema never triggers rollback. Initial loading is synchronous. Each store commits independently.

Observation retention defaults to 90 days. Saved versions can outlive ordinary events. **Delete history** clears journals and approved setups, while connected equipment can be rediscovered immediately. Forgetting a credential does not remove historical reports. Keep exported copies separate.

## Simulation and handoff

[Desk dock](../Sources/Demo.swift) injects a fixed clock and two stable serial-event IDs. [Home Lab](../Sources/Lab.swift) adds independent switch and workload observations plus example associations. The sample uses the production reducers in memory. [Native capture](../Sources/Media.swift) renders the app's own views and exports PNG and GIF assets with ImageIO. The [verifier](../scripts/VerifyMedia.swift) checks dimensions, animation timing and file limits.

[Hardware and timeline reports](reports.md), [SVG diagrams](topology.md#export-a-diagram) and [Blackbox v1](portpilot-events.md) use separate field policies. All are user-selected local exports. [Safe eject](../Sources/Eject.swift) revalidates the selected removable hardware before requesting a standard Disk Arbitration unmount. Provider adapters never change remote configuration.
