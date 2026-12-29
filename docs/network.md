# Network topology

**Open Network topology from Connections or the menu bar.** ⌘3 returns to the accessory view. Select a USB Ethernet accessory first to prefer its BSD interface. The view also works without a USB accessory.

## Try it in 30 seconds

1. Click **Try sample network**. No live network reading or external tool is used in the sample.
2. Follow port 24 from Studio switch to Core switch. Select its router port. The path shows one route through reported links. Use Home to return.
3. Choose **Services** to see separate advertisements. A printer may still be physically connected even after it stops advertising.
4. Choose **Save sample baseline** and **Simulate changes**. Compare the switch port, Ethernet negotiation, gateway, DNS and printer advertisement. Return to Devices and exit the sample to resume live hardware monitoring.

![PortPilot switch map showing the port assigned to each connection](media/network-topology.png)

## What the Mac can tell you

| Source | What you can learn | Important limit |
| --- | --- | --- |
| IOKit and local interface metadata | Mac, dock, adapter and BSD interface | The accessory chain appears only for an unambiguous inventory association. |
| macOS interface and System Configuration state | IP addresses, prefix lengths, gateways, DNS, status and reported Ethernet media | A link rate measures negotiation. A gateway is a routing choice. Neither identifies a physical switch port. |
| Bonjour, after opting in | Advertised IPP printers and SMB shares, with an address if resolved | Results span active local interfaces. A service is neither proof of device identity nor a complete device inventory. |
| Existing LLDP agent, on demand | Direct neighbor's advertised system name, port identifier and description when present | Availability depends on the switch and local software. The description may include the model. |
| Administrator-provided port map | Switches, models, ports, endpoint addresses and additional hops | Explicit reports only. An unmanaged switch may remain invisible. |

The Mac view refreshes every 15 seconds while the app is active. Use the refresh control for an immediate reading. The primary route may use Wi-Fi or a tunnel even when Ethernet is connected. System DNS is shown as a fallback when per-interface DNS is unavailable. VPN split DNS may apply additional rules. The app does not check Internet reachability.

## Service visibility

Click **Services → Browse with Bonjour** on a network you are allowed to review. If prompted, allow local network access for PortPilot. Declining leaves local configuration and the file viewer available. Use **Stop browsing** to end the session. Leaving Network, closing the window or changing the selected interface also stops it. The browser requests only the two named service types and resolves their published addresses. It does not sign into devices, scan address ranges or open shares.

![Bonjour advertisements with separate service names, types and available addresses](media/network-services.png)

A quiet browser or a denied request means an absence cannot be established. If no advertisements are visible, PortPilot withholds disappearance comparisons. When other results are available, a missing service means only that its advertisement was not seen. Consider sleep, multicast filtering and differing active interfaces before investigating a change.

## Switch evidence

**Read local LLDP** requests a point-in-time report from an already running, authorized lldpd installation using its local lldpcli utility in a standard Homebrew or /usr/local installation. It does not install, configure or start a daemon. If no compatible agent exists, use the switch map. Check the report again after moving a cable. A system description and advertised name are claims by the neighbor.

**Open switch map** accepts the [PortPilot v1 schema illustrated here](sample-switch-map.json). Your administrator can convert an authorized controller export to this small interchange file. PortPilot does not log into a switch or automatically understand arbitrary vendor exports. No credential goes into the map. Open the supplied example through the built-in simulation. Its example address intentionally will not match most live Macs.

- Use a local UTF-8 JSON file of at most 1 MiB. Set `version` to 1, `observed` to the original UTC observation time using whole seconds, and `interface` to the selected BSD name.
- Each node needs a unique `id`, a display `name` and a `role`. The local node must have ID `mac` and an `ip` on the selected interface, without its prefix length. For other nodes, `ip`, `vendor` and `model` are optional. The interface and address check prevents simple mismatches but cannot authenticate the file or the network.
- Each link joins IDs `a` and `b` with `portA` and `portB`. Use `lldp` for an explicit neighbor report, `controller` for an explicit controller association, or `inferred` for an uncertain relationship. A forwarded or learned address alone cannot establish a direct physical cable. PortPilot excludes inferred links from the reported path and the saved attachment.
- File limits are 512 nodes and 1,024 links. Click a port to explore the next switch, select a device from the picker or choose **Home**. The path is a shortest path in this report, not the traffic route. A timestamp older than 15 minutes or more than a minute in the future marks the map historical and excludes its attachment from current comparisons. **Reload map** rereads the chosen file.

## Saving a baseline

Save a named snapshot after reviewing the selected interface. Choose it under **Saved networks** to compare with the current selection. These are manual reference points. There is no automatic trust decision. Missing inputs get an explicit “not comparable” label.

![Network comparison with a changed link speed and reported port](media/network-compare.png)

Only saved baselines are written to `~/Library/Application Support/PortPilot/networks-v1.json`. This local plaintext file can contain a label, timestamp, interface settings and addresses, service names and the optional attachment summaries. No map file or LLDP dump is copied. Delete a selected baseline from Compare. Network baselines are separate from accessory history. They are excluded from incident exports, Blackbox v1 events, screenshots and GIFs. Never publish a real switch map or personal network screenshot.
