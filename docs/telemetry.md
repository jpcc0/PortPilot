# Interface details and activity

Open **Activity** from the sidebar. Use the interface name in the toolbar to select a link. Choose **Interface** for configuration or **Activity** for traffic. A dock or USB adapter appears in the path when the hardware inventory has exactly one match for the selected BSD interface.

## Reading the chart

The solid blue line shows received traffic. The dashed orange line shows sent traffic. Choose **1 min**, **5 min** or **15 min** and point at a reading to inspect both directions. The vertical scale adjusts to the visible readings. A blank portion of the chart means PortPilot has no readings for that interval.

Three different measurements can appear together.

| Reading | Meaning |
| --- | --- |
| USB link | The adapter’s connection to the Mac or hub, as reported by IOKit. Other devices can share that bus. |
| Ethernet link | The active Ethernet media rate and duplex mode reported by macOS. A configured speed on a disconnected port does not establish a negotiated rate. |
| Throughput | The change in the interface’s received or sent byte count, multiplied by eight and divided by elapsed seconds. When the Ethernet rate is known, each direction also shows its share of that rate. |

**Connection** takes a short receive-rate sample for the selected live interface. The sample uses two readings about a second apart. Select **Activity** for both directions over time. A quiet link can show little traffic even with fast negotiation.

In the [sample lab](network.md#try-the-sample-lab), compare **5 Gb/s USB** with **100 Mb/s Ethernet**. Choose **Simulate fix** in Connection to see **1 Gb/s Ethernet** again. All sample rates use synthetic counter data.

![Activity for a simulated Ethernet interface with separate link and traffic measurements](media/activity.png)

## Choose how long to observe

**Connection** samples local counters once per second while the live view is active and visible. Moving to Saved, leaving the view or closing the window stops this sampler. The separate [local check schedule](monitoring.md) keeps reading device and interface metadata.

**Ordinary Activity** reads the selected link about once per second while the app is active and the chart is open. A rate needs two readings. The chart holds up to 900 rates in memory. Pausing, leaving Activity or deactivating the app stops foreground sampling. Resuming, a counter rollback, interface replacement or a long gap can start the chart over.

**Enable replay** starts a separate, opt-in rolling recording of the chosen interface. It stays pinned when you inspect another interface or close the window. **Keep** selects 1, 5 or 15 minutes. Pausing or a counter reset leaves earlier segments visible until they expire. Click the chart or use the slider to align rate changes with link, route and accessory events. **Stop and clear** discards the recording. Enabling replay cannot recover earlier live traffic.

Try **Activity → Try replay** in the sample. Look for a break between valid readings. A gap means the rate is unknown. The optional menu bar rate display follows live samples while you inspect earlier readings. See [replay controls and limits](replay.md).

![Simulated replay with distinct sampling segments and connection events](media/replay.png)

## Understanding the observations

- **Duration.** Observed active time covers the current observation while the link reports active. Last configuration is the kernel’s most recent administrative change. The physical connection may have started at a different time.
- **Health.** Byte, packet, error and queue-drop totals are cumulative OS counters. Local drops may reflect queue pressure. These readings cannot establish end-to-end packet loss, Internet speed, latency or another device’s reachability. A dash or “Unavailable” means the source did not supply a usable value.
- **Routing.** IPv4 and IPv6 can have different primary interfaces. Default gateways come from the primary route for each family. A service router belongs to the selected interface and may apply only to some destinations. Service order is the one-based position in the macOS network service list. A VPN or a more specific route can change the path traffic takes.
- **DNS and DHCP.** Interface DNS comes from matching network services. System DNS is a fallback. Split DNS can select other resolvers. The DHCP server and lease dates appear when macOS supplies them. PortPilot never renews a lease.
- **Identity and security.** A tunnel can belong to a macOS service. PortPilot labels a VPN only when matching active service information supports that label. The manufacturer comes from a controller or matched accessory description. The last three MAC octets are masked. Wi-Fi security comes from the active interface’s CoreWLAN security type. The firewall reading is the Mac’s application firewall setting. None of these values authenticates a network or device.

## Privacy and verification

The inspector reads local configuration and aggregate counters. It performs no packet capture, probes, speed tests or address scans. It never requests Wi-Fi network names, access point identifiers or passwords. Traffic series, replay data, the masked MAC display and lease details are excluded from serialized interface settings. A report can still include a vendor label or address supplied by a controller.

PortPilot automatically records local network observations in its incident history. Plaintext history can contain addresses, DNS, route, link, VPN, Wi-Fi security and application firewall settings, plus advertised service names and infrastructure reports you choose to open. Use **Settings → Local history** to set retention. Saved versions stay until deleted. Keep screenshots and saved networks private.

[Bonjour and LLDP](network.md) are separate, user-initiated sources. Bonjour can request Local Network access and uses DNS-SD for advertised printers and file shares. Incomplete, empty or unresolved sessions cannot establish service disappearance. LLDP reads an existing local agent’s report on demand. No LLDP client or agent is installed or started automatically.

Run `./scripts/test` for synthetic configuration, privacy, discovery lifecycle and counter tests. `./scripts/test --live-check` also reads local interface settings and samples counters twice. The live checks do not require discovery or controller credentials. Keep private diagnostic output out of Git.
