# Interface details and activity

In **Network**, choose an interface in the sidebar. Open **Interface** for its current configuration or **Activity** to measure traffic. A dock or USB adapter appears in the path when the hardware inventory has exactly one match for the selected BSD interface.

## Reading the chart

The solid blue line shows received traffic. The dashed orange line shows sent traffic. Choose **1 min**, **5 min** or **15 min** and point at a reading to inspect both directions. The vertical scale adjusts to the visible readings. A blank portion of the chart means PortPilot has no readings for that interval.

Three different measurements can appear together.

| Reading | Meaning |
| --- | --- |
| USB link | The adapter’s connection to the Mac or hub, as reported by IOKit. Other devices can share that bus. |
| Ethernet link | The active Ethernet media rate and duplex mode reported by macOS. A configured speed on a disconnected port does not establish a negotiated rate. |
| Throughput | The change in the interface’s received or sent byte count, multiplied by eight and divided by elapsed seconds. When the Ethernet rate is known, each direction also shows its share of that rate. |

Try the sample network to see a **5 Gb/s USB** adapter with **1 Gb/s Ethernet**. The simulated readings show how much traffic the interface carried. Choose **Simulate → Ethernet slows** to see the same adapter with a **100 Mb/s** Ethernet link. Sample data stays in memory and uses a repeatable, simulated history.

![Activity for a simulated Ethernet interface with separate link and traffic measurements](media/activity.png)

## Understanding the observations

- **Timing.** Live readings start after two samples. PortPilot samples one selected interface about once a second using the kernel’s 64-bit interface counters. It keeps up to 900 rates in memory. Pausing, leaving Activity or deactivating the app stops sampling. Resuming starts a new observation. Counter decreases, interface replacements and long gaps discard the previous rate history.
- **Duration.** Observed active time covers the current observation while the link reports active. Last configuration is the kernel’s most recent administrative change. The physical connection may have started at a different time.
- **Health.** Byte, packet, error and queue-drop totals are cumulative OS counters. Local drops may reflect queue pressure. These readings cannot establish end-to-end packet loss, Internet speed, latency or another device’s reachability. A dash or “Unavailable” means the source did not supply a usable value.
- **Routing.** IPv4 and IPv6 can have different primary interfaces. Default gateways come from the primary route for each family. A service router belongs to the selected interface and may apply only to some destinations. Service order is the one-based position in the macOS network service list. A VPN or a more specific route can change the path traffic takes.
- **DNS and DHCP.** Interface DNS comes from matching network services. System DNS is a fallback. Split DNS can select other resolvers. The DHCP server and lease dates appear when macOS supplies them. PortPilot never renews a lease.
- **Identity and security.** A tunnel can belong to a macOS service. PortPilot labels a VPN only when matching active service information supports that label. The manufacturer comes from a controller or matched accessory description. The last three MAC octets are masked. Wi-Fi security comes from the active interface’s CoreWLAN security type. The firewall reading is the Mac’s application firewall setting. None of these values authenticates a network or device.

## Privacy and verification

The inspector reads local configuration and aggregate counters. It performs no packet capture, probes, speed tests or address scans. It never requests Wi-Fi network names, access point identifiers or passwords. The chart, masked MAC, controller vendor and lease details are excluded from serialized interface settings.

PortPilot automatically records local network observations in its incident history. Plaintext history can contain addresses, DNS, route, link, VPN, Wi-Fi security and application firewall settings, plus advertised service names and infrastructure reports you choose to open. Use **Settings → Local history** to set retention. Saved versions stay until deleted. Keep screenshots and saved networks private.

[Bonjour and LLDP](network.md) are separate, user-initiated sources. Bonjour can request Local Network access and uses DNS-SD for advertised printers and file shares. Incomplete, empty or unresolved sessions cannot establish service disappearance. LLDP reads an existing local agent’s report on demand. No LLDP client or agent is installed or started automatically.

Run `./scripts/test` for synthetic configuration, privacy, discovery lifecycle and counter tests. `./scripts/test --live-check` also reads local interface settings and samples counters twice. The network test prints only aggregate counts and does not start discovery.
