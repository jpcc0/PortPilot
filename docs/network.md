# Follow a connection

Start in **Connection**. Look for the selected interface, local address and default route. **Default route** shows the primary interface reported by macOS. **Inspecting** identifies the interface you are viewing. It may differ from the default. IPv4, IPv6 and a VPN can use different paths. Open the menu bar icon for the first default link, its observation time and a change for that interface. Expand **Route details** for other default routes. **Historical** marks an earlier event. After a missed check, the last known route retains its timestamp.

The Mac can report its own configuration without a controller. A switch normally forwards frames without telling the Mac who else is attached. An IP address, gateway or client list alone cannot identify a physical socket. PortPilot never sweeps the subnet. It needs more evidence to draw the next hop.

## Try the sample lab

Run `./scripts/demo --network` from the checkout or choose **Workspace → Try sample lab**. The demonstration uses synthetic readings in memory.

1. **Home Lab** opens with Ethernet at 100 Mb/s. **Current** shows This Mac on Lab switch port 14 with address `192.0.2.42` and VLAN 20. The USB adapter can still report a 5 Gb/s bus link.
2. Choose **Saved**. The previous port is 07 and the negotiated Ethernet rate is 1 Gb/s. Return to **Current** and choose port 12 to inspect the NAS. Select the switch illustration to return to the Mac's assignment.
3. Choose **Review changes**. Check the old value, current value and source for each difference. **Check again** repeats the simulated observation. **Simulate fix** returns the lab to its earlier configuration. Recheck and open **Timeline** to see the result.
4. Choose **Office** in the sidebar. The same adapter still has local readings. **Switch port unknown** means this environment lacks comparable socket evidence.
5. Return to Home Lab. In [Inventory](inventory.md) choose **Web service → Trace to port** (⌘T). Follow **Worker 2 → Pi 2 → Lab switch · Port 02**. The sample includes an explicit association between the worker and the Pi. A physical switch report supplies the port.
6. Choose **Use this Mac** to resume live observation.

![Simulated Home Lab showing the Mac's path and a slower Ethernet link on port 14](media/connection.png)

## Choose an interface

Open **Topology** in the sidebar or **Workspace → Network** (⌥⌘2). Use the BSD interface name in the toolbar to choose an interface or saved network. The section picker provides **Topology**, **Interface**, **Activity**, **Services**, **Sources** and **Compare**. It becomes a menu at narrow widths. **Follow default route** returns to the primary interface.

**Interface** shows available IPv4 and IPv6 settings, negotiated media, masked MAC address, service priority, DNS source, DHCP and local security indicators. [Activity](telemetry.md) measures traffic using aggregate counters. Enable [replay](replay.md) before troubleshooting if you want a local history of the next interruption. Traffic, USB bus rate and Ethernet negotiation are separate readings.

Live mode keeps observing local configuration while other workspaces are open. Changes trigger a refresh. A shared [local check](monitoring.md) also runs every 30 seconds by default, including when the window is closed. Press ⌘R in the live network view for a manual refresh. Failed reads can leave historical values visible. Changing links, a new environment or a sleep gap can invalidate optional sources.

## Find a port

Under **Switch port unknown**, expand **Switch sources** or choose **Find my port…**. You can also use **Network sources** in the network toolbar. Opening reports can add private data to local history.

| Available evidence | What to do |
| --- | --- |
| The Mac has an existing LLDP agent | Choose **Read local LLDP**. PortPilot asks an existing local `lldpd` service through `lldpcli`. It installs and starts neither program. A neighbor may advertise a name or port. An ambiguous report cannot establish the socket. |
| An authorized controller is available | Use [Sources](providers.md), preview the inventory and choose **Open in Topology** or **Show**. Some controllers can report wired client assignments. A connected client may be behind another switch or bridge. UniFi's **Read ports** loads detail for the chosen adopted device on demand. |
| You have an exported map | Choose **Import switch map…**. **Reload map** reads the same file again. Preserve its actual observation time. |
| Only a physical label is known | Choose **Identify unmanaged switch…** to record a manual switch and optional port. PortPilot cannot validate that label or discover other clients from it. |
| A printer or share advertises itself | **Services → Browse with Bonjour** looks for IPP printers and SMB shares across active interfaces. Advertisements cannot locate a switch port. |

Bonjour can trigger a Local Network prompt. If denied, local configuration remains available. Check macOS privacy settings and start browsing again. **Stop browsing**, leaving the Network workspace, closing the window or changing interfaces ends the browse. An incomplete, unresolved or empty browse cannot establish disappearance. A missing advertisement can reflect filtering or sleep. **Close network sources** clears open reports and stops browsing. It leaves retained evidence intact.

If a reported connection conflicts with an offline device or port, the attachment stays unverified. Select a port to inspect that exact socket. With multiple claimants, the socket can have its own reported settings, but there’s no single client address to show. Request fresh evidence from the source before confirming a fix.

The [topology guide](topology.md) explains the difference between a local observation, reported association, logical relationship, manual label and inference.

## Compare and verify

**Save this setup** (⌘S in Connection) saves hardware, the selected interface and available reports together. Keeping the active environment's name adds a version. **Saved versions → Use this version** explicitly changes the reference. A suggested location never grants approval. A hardware approval remains a separate decision in **Devices**.

For a network-only baseline, use the bookmark or ⌘S in Network. Choose a **Saved networks** entry under the interface menu. **Environment reference** returns to the active setup's network version. **Compare** shows comparable fields and missing evidence.

- The same adapter in a different environment has a separate history. A missing controller does not erase local DNS, route or link comparisons.
- Sources retain independent reports. Moving a client between two reported sockets can produce one move even when both switches remain. A shared port, multiple competing assignments, an aggregate or a trunk can prevent a conclusion.
- A device becoming visible can reflect changed permissions. A partial inventory cannot prove removal. Expired evidence cannot verify a repair.
- **Check again** refreshes local evidence. It does not contact a controller automatically. Reopen an authorized source to supply fresh port evidence. A matching local rate alone cannot verify the switch assignment. Look for **Still changed**, **Unverified**, **Matches reference** or **Recovered**. The app cannot identify which cable or switch setting caused a change.

![Saved and current switch assignment and link speed with the evidence beside them](media/before-after.png)

## PortPilot map format

[Example v1 map](sample-switch-map.json) shows the shape of a file. It uses synthetic addresses, an old observation time and no comparison scope. Use a real, authorized observation to inspect your Mac's current link.

- Use a local, regular UTF-8 JSON file up to 1 MiB. Set `version` to 1, `observed` to the actual ISO 8601 observation time and `interface` to the selected BSD name.
- Include 1–512 `nodes` with unique `id`, a `name` and a `role`. The node with ID `mac` needs an `ip` matching an address on the selected interface without its prefix length. Optional node fields include `ip`, `vendor`, `model`, `firmware`, `availability`, `advisory`, `vlan`, `area`, a Boolean `ambiguous` and up to 256 distinct `services` strings.
- Include up to 1,024 `links` between distinct existing IDs `a` and `b`, each with `portA`, `portB` and `evidence`. Allowed evidence values are `lldp`, `controller`, `manual`, `logical` and `inferred`. Optional fields include `speed`, `vlan`, `poe`, `utilization` and Boolean `trunk` and `aggregate` flags. The Mac endpoint's port must match the selected interface for an assignment.
- Optional `ports` lists up to 4,096 records. Each `device` must reference a node, with a unique port `name` on that device. Optional fields are `state`, `speed`, `vlan`, `poe`, `utilization` and a Boolean `uplink`. A port record does not identify its occupant without link evidence.
- Give comparable reports a stable, non-sensitive `scope` for one source, site and inventory selection. Change it when coverage or permissions change. PortPilot separates file imports from live profiles. Omitting scope gives each new import a separate identity. Only set `complete` to `true` for an exhaustive inventory. An absence comparison requires both snapshots to be complete and comparable.
- Use nonempty, single-line text up to 100 Unicode scalars per string. Use strings with units for rates and power. Omit unavailable fields. Keep credentials out of every field.

The address check catches simple mismatches and cannot authenticate a report. A map more than 15 minutes old or more than one minute ahead of the clock is historical. A single unambiguous, eligible reported switch assignment is needed for the Mac's port view.

## What stays on this Mac

PortPilot uses plain text under `~/Library/Application Support/PortPilot/`. The [storage guide](architecture.md#local-storage-and-deletion) covers the hardware journal, network baselines, incident casebook and recovery copy. Opened reports can include addresses, service names, firmware, VLANs, ports and other identifying details. Traffic samples, masked MAC display and DHCP lease details stay in memory.

Delete individual network references in **Compare** and environment versions in **Saved versions**. **Settings → Local history** controls retention and deletion. Connected equipment can be recorded again. Remove saved provider profiles separately in **Sources**. Review the [report and diagram privacy limits](reports.md) before sharing files.
