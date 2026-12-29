# Network topology

Open **Workspace → Network** (⌥⌘2), or choose **Network topology** in the menu bar. Select a USB Ethernet accessory before opening Network from Devices to prefer its BSD interface. The view also works with built-in Ethernet, Wi-Fi and tunnel interfaces. Use the sidebar button to show interfaces and saved networks.

**Live mode records network changes locally**, even when another workspace is open. A controller read, Bonjour browse or local LLDP lookup requires a separate action. [Review what stays on this Mac](#what-stays-on-this-mac) before adding evidence.

## Try the sample

1. Choose **Try sample network**. The sample uses synthetic observations in memory. It does not call controllers, read credentials or start a live browser.
2. Select **Studio switch** in **Topology**. Open the inspector with ⌘I and follow the connection on port 24 to **Core switch**. Select **Path** to isolate a route. Choose **Logical** to inspect the route and virtualization relationships.
3. Open **Interface**, **Activity** and **Services** to see the differences between configuration, measured throughput and advertised services.
4. Click **Save sample baseline**, then **Simulate changes**. In **Compare**, review the switch port, negotiated speed, gateway, DNS and printer visibility. The **Simulate** menu can change one condition at a time. Check **Security** and **Timeline** for the resulting evidence.
5. Choose **Exit sample** to return to live observation.

![Simulated physical topology with the Mac, network hardware and reported switch connections](media/network-topology.png)

## Read the map

Drag the diagram to pan and pinch to zoom. **Fit** (⌘0) shows the visible diagram. Search for a device or port with ⌘F. Use **Map options** to step between matches, collapse or expand branches and hide inferred links. The question mark opens the evidence legend. Select a device to inspect its source, addresses and reported ports.

| Evidence | What it supports |
| --- | --- |
| Observed | macOS identifies the local interface. A dock or adapter chain appears only for a unique hardware association with that BSD name. |
| LLDP | A neighbor advertised its identity and possibly a port. A report can be incomplete or out of date. |
| Controller | An administrator or controller supplied an association. A client can sit behind additional equipment on the reported port. |
| Manual | You entered a switch or port description. The map labels the path manual. |
| Logical | macOS reported a gateway or a source reported a virtual relationship or a parent without a physical port. |
| Inferred | The source supplied a possible association. It cannot establish a path from this Mac. |

**Physical** shows local hardware and supplied connections. Use **Accessories** or **Map options → Show other accessories** to hide or reveal sibling USB branches. Choose **Inspect accessory** in the inspector to open a hardware record. **Logical** focuses on routing and virtual relationships. Separate inventory groups can have no known path to the Mac. A diagram can contain loops and several possible routes. A highlighted path follows the evidence in the snapshot and cannot establish where a packet traveled.

![Logical view showing the configured gateway and virtual relationships](media/logical.png)

Use **Export diagram** to save the visible branches as SVG. Default redaction substitutes device roles and numbers. The diagram still reveals structure and the selected path. Including labels and link details can expose private names, ports and addresses.

## Inspect the local connection

**Interface** shows the available hardware association, masked MAC, USB and Ethernet rates, duplex, MTU, service priority, address methods, masks, DHCP lease, routers, DNS and local security settings. IPv4 and IPv6 can have different primary interfaces. System DNS is a fallback when the selected interface has no published resolver list. A VPN may use split DNS. An unconfirmed tunnel alone cannot identify a VPN.

macOS configuration changes trigger a refresh. The app also checks every 15 seconds while active, or when change notifications are unavailable. Use ⌘R for a manual refresh in live Network. A failed reading marks the previous information stale. Changing interfaces or losing the connection can clear optional sources. Reopen them for the new link.

**Activity** samples the selected interface's local counters approximately once per second in the foreground. Choose 1, 5 or 15 minutes and hover to read a point. Pausing and resuming starts a fresh observation. The chart measures received and sent bits per second. USB and Ethernet rates describe separate negotiated links. Counter resets, interface changes and long sampling gaps restart the series. Queue drops and errors are local counters. They cannot measure end-to-end loss or Internet speed.

![Activity showing received and sent throughput and interface totals](media/activity.png)

## Add authorized evidence

- **Services → Browse with Bonjour** looks for local IPP printers and SMB shares across active interfaces. macOS may request Local Network access. Use **Stop browsing** to end the session. Leaving Network, closing the window or changing interfaces also stops it. A quiet, unresolved or incomplete browse cannot establish that a service disappeared. Service comparisons resume after a nonempty set settles. A missing advertisement can reflect sleep or filtering.
- **Network sources → Read local LLDP** asks an existing local `lldpd` service for its current neighbor report using `lldpcli`. PortPilot does not install or start the daemon. A repeated or ambiguous record is rejected.
- **Network sources → Identify unmanaged switch** replaces the open map with your label and an optional port. Manual entries stay separate from a reported switch assignment.
- **Controllers** reads an explicitly configured API on demand. **Add source → Read controller inventory** opens the same panel. See [supported providers, credentials and limits](providers.md). Review the inventory before choosing **Open in Topology** or **Show** on a row. Return to Controllers for the cached preview without another request.
- **Network sources → Import switch map** reads a local file. **Reload map** rereads that file. **Close network sources** removes the displayed reports and stops browsing. It leaves existing local history intact.

## PortPilot map format

Use this [example v1 map](sample-switch-map.json) as an interchange format for authorized exports. The sample addresses are illustrative. Adapt the file to the selected interface and preserve the report's original observation time.

- Supply local UTF-8 JSON of at most 1 MiB with `version` equal to 1, `observed` as an ISO 8601 timestamp and `interface` set to the BSD name.
- Include 1–512 `nodes`. Each needs a unique `id`, a `name` and a `role`. The node named by ID `mac` requires an `ip` matching a selected interface address without the prefix length. Optional fields include `ip`, `vendor`, `model`, `firmware`, `availability`, `advisory` and `vlan`.
- Include at most 1,024 `links`. Each joins distinct existing IDs `a` and `b` with `portA`, `portB` and `evidence`. Use `lldp`, `controller`, `manual`, `logical` or `inferred` according to the source. Optional fields include `speed`, `vlan`, `poe` and `utilization`. Use strings with units where applicable.
- Keep identifiers, labels and optional fields nonempty, single-line and at most 100 Unicode scalars. Omit unavailable fields. Use stable identifiers for comparisons. Keep credentials out of all fields.

The interface and address check catches simple mismatches. It cannot authenticate a report. A timestamp more than 15 minutes old or more than one minute ahead marks a map historical. Historical maps remain inspectable and are excluded from current comparisons. Only a single reported LLDP or controller link at `mac` establishes a map attachment.

## Compare and investigate

Save a named baseline with ⌘S. Choose it under **Saved networks** to compare with the selected interface. Missing inputs are marked when a comparison is unavailable. The newest saved baseline for an interface also informs incident review. Compare reports of the same scope, since a permission change or filtered inventory can remove entries. The **Environments** workspace saves hardware and network settings together. A suggested match never approves hardware.

![Comparison of the saved network with a simulated change](media/network-compare.png)

## What stays on this Mac

PortPilot stores local JSON in `~/Library/Application Support/PortPilot/` as **plain text**.

| File | Contents |
| --- | --- |
| `incidents-v1.json` | Automatic incident evidence, recent interface snapshots, addresses, DNS, available LLDP summaries and comparable Bonjour names. Opening a current controller or file map can retain its stations, ports and related details. Saved environments, notes and review marks also live here. |
| `networks-v1.json` | Manually saved network baselines, including available infrastructure, interface settings and service names. |
| `history-v1.json` | Accessory observations, versions and preferences. |

Traffic samples, the masked MAC display and DHCP lease details stay in memory. Controller credentials live in Keychain. **Compare → Delete baseline** removes a single reference. Delete a saved environment separately in **Environments**. Settings controls observation retention. **Delete history** clears the journals, saved environments, baselines and hardware approvals. Current connections can be recorded again. Remove controller profiles separately under **Controllers → Load from Keychain → Forget**. Review [export limits](reports.md) before sharing any report.
