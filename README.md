<img src="docs/media/portpilot-icon.png" width="80" align="right" alt="PortPilot cable and connector icon">

# PortPilot

PortPilot shows what’s connected to your Mac, keeps local readings up to date and helps you find what changed since your setup last worked.

![In the simulated lab, Ethernet drops from 1 Gb/s to 100 Mb/s, the Mac moves to port 14, and a fresh check verifies recovery](docs/media/portpilot.gif)

[Illustrated guide](https://jpcc0.github.io/PortPilot/) · [Compare Thunderbolt ports](https://jpcc0.github.io/PortPilot/#thunderbolt) · [Automatic checks](https://jpcc0.github.io/PortPilot/#monitor) · [Sample lab](https://jpcc0.github.io/PortPilot/#lab) · [Keyboard shortcuts](https://jpcc0.github.io/PortPilot/#shortcuts)

## Install on your Mac

**PortPilot 1.5.0** targets macOS 13 or later on Apple Silicon. Install [Apple Command Line Tools](https://developer.apple.com/xcode/resources/) with `xcode-select --install` if needed. Then run these commands in Terminal.

```sh
git clone https://github.com/jpcc0/PortPilot.git
cd PortPilot
./scripts/setup --install
```

PortPilot builds locally, verifies the app, installs it in your user Applications folder and opens **Connection**. No account, admin password or package manager is needed. For your next launch, open **PortPilot** in Spotlight or run `open ~/Applications/PortPilot.app`.

- **Start at sign-in** by choosing **PortPilot → Settings → Open PortPilot at login**. For a fresh install, you can use `./scripts/setup --install --login` as the third command above. If macOS requests approval, follow the Login Items link in Settings.
- **Run from the checkout** with `./scripts/setup`. Login startup needs the installed copy.
- **Upgrade** by quitting the installed app, reviewing the updated checkout and running `./scripts/setup --upgrade`. The installer never silently replaces an existing copy. [Build, signing and rollback](docs/build.md)
- **Build artifacts** are available through the manual [packaging workflow](.github/workflows/package.yml). Local builds are ad hoc signed. There’s no notarized download for this version. Keep Gatekeeper enabled.

## Which Thunderbolt port should I use?

Open **Workspace → Thunderbolt** (⌥⌘9). PortPilot highlights the idle ports on your Mac with the highest **Up to** speed reported by macOS, including ties. A display connected at 20 Gb/s tells you its current link speed. The same port might support a faster SSD. PortPilot keeps connected links separate and leaves missing speeds unknown.

To match a port number to a physical socket, choose **Find a port** and wait for the first reading. Plug one Thunderbolt device directly into the Mac, then choose **Check again**. When PortPilot finds one new connection, give it a name like **Rear center**. PortPilot saves the label on your Mac. Eject mounted drives before moving their cables.

[Try the interactive example](https://jpcc0.github.io/PortPilot/#thunderbolt) or run `./scripts/demo --thunderbolt` to try it in the app with simulated data. [How to read the results and identify ports on supported Macs](docs/live.md#thunderbolt-ports)

## Keep readings current

Close the window and use the port icon in the menu bar. **Quit** stops monitoring. Open **Settings → Refresh this Mac** to choose 15 seconds, 30 seconds (default), 1 minute or 5 minutes.

| Source | When it updates |
| --- | --- |
| Devices and local network | On changes, on wake and on a timer while PortPilot runs. Returning to the app or opening the menu checks older readings. Choose **Refresh now** to request both local sources. |
| Thunderbolt ports | On demand when you open **Thunderbolt**, choose **Find a port** or click **Check again** in that view. |
| Traffic | The foreground Connection view samples the selected interface each second. [Replay](docs/replay.md) is a separate, opt-in rolling recording. |
| Switches and optional services | Read a configured source, reload a report or request an LLDP reading. Local refreshes never sign in to controllers. Reports over 15 minutes old drop out of current comparisons. |

Click **Auto · 30s** in the sidebar to inspect the last successful checks. A missed local check preserves the last known facts and retries automatically. A stale value can’t confirm recovery. In **Saved** you are viewing a dated reference, even while current readings update.

<img src="docs/media/settings.png" width="480" alt="Sample Settings show the login control, a 30-second refresh interval, notifications and retention">

<details>
<summary>Watch a missed check and recovery in the sample lab</summary>

![A simulated missed check leaves the saved reference intact. A retry reveals a changed port and speed before a fresh reading verifies recovery.](docs/media/fresh.gif)

Choose **Try sample lab → Simulate → Miss a network check**, then **Retry sample check**. [How checks and expiry work](docs/monitoring.md)

</details>

## Try the two-minute lab

Run **`./scripts/demo --network`** or click **Try sample lab**. All screenshots and recordings here use simulated data. The lab runs in memory, away from your devices, controller credentials and live history.

1. Click **Saved** and **Current**. Follow This Mac through the Desk dock and USB Ethernet adapter. The USB bus still reports 5 Gb/s. The Ethernet link went from 1 Gb/s to 100 Mb/s. Measured download traffic is shown separately.
2. Select **12** for the NAS. Switch between readings without losing the NAS. Select **14** to inspect the Mac, its address, VLAN, source and observation time.
3. Choose **Review changes**, then **Check again**. The link is still slow. Choose **Simulate fix**, then **Check again** to confirm the new reading. The two changes alone cannot tell you which cable or port caused the slowdown.
4. Choose **Office**. The adapter is the same and local readings still work. There is no switch report here, so the port is unknown.
5. Return to **Home Lab**. In **Inventory**, search for **Web service**. Follow its placement to **Worker 2**, the example user link to **Pi 2**, then **Locate port 02**. Each step has its own evidence.

![Home Lab showing a numbered switch with eight active ports and port 14 selected](docs/media/connection.png)

<details>
<summary>Inspect the before and after readings</summary>

![The slowdown and port move are listed together with their sources and a reversible next check](docs/media/before-after.png)

![Fresh readings confirm that port 07 and the gigabit link are back](docs/media/recheck.png)

</details>

## Use real equipment

Live monitoring starts when you open the app. If you’re in the lab, choose **Use this Mac**. Start with the default route and local address. **Save this setup** records a reference for the current environment. Save another version to keep the old one, or select a previous version under **Saved versions**. A suggested match needs your decision. Approval records what you expect and cannot certify the identity or safety of a device.

| What you have | What you can learn |
| --- | --- |
| Mac and accessories | USB controllers, hubs, composite functions, disks, mounted volumes, keyboards, audio, cameras, serial paths and Ethernet adapters when macOS exposes them. Thunderbolt and USB4 associations depend on registry evidence. |
| Ethernet, Wi-Fi or VPN | Local IPv4 and IPv6 addresses, prefixes, route, DNS, available DHCP and media details, interface totals, errors and observed rates. The route can vary by address family or destination. |
| Unmanaged switch | Your Mac can show its own address and negotiated link. Without a neighbor report or a controller it generally cannot identify the socket, other clients or the next switch. You can add a manual label. |
| Optional sources | Read a local LLDP agent, import an [administrator map](docs/network.md#portpilot-map-format), or open **Sources** for a configured provider. Opt-in Bonjour shows advertised printers and file shares. A missing advertisement cannot prove an outage. |

**Check again** refreshes local readings. An expired source, a missing value or a different controller cannot prove a fix. Explicitly read a controller again when you need fresh evidence. **Readiness** lets you require a wired default route, a minimum gigabit link, a dock, four ready nodes or specific devices. Each check explains its evidence or what is missing.

### Follow the path

![Network topology with dock accessories, Ethernet, two switches, four Raspberry Pis, a router, printer, NAS, access point and virtualization host](docs/media/network-topology.png)

[Atlas controls and export](docs/topology.md) · [Network evidence and map format](docs/network.md) · [Inventory and reversible links](docs/inventory.md)

**Sources** supports optional reads from UniFi, Meraki, MikroTik, Omada, Aruba Central, Proxmox, Tailscale, Home Assistant and Kubernetes/K3s. Use a dedicated least-privilege credential for an installation you administer. Review the preview before opening the inventory. Authentication and available fields vary by product. The adapters are fixture-tested. [Permissions, API limits and sanitized imports](docs/providers.md)

<details>
<summary>Explore the map, source records and traffic</summary>

![Expanding and collapsing physical branches, then switching to logical relationships](docs/media/expand.gif)

![Selection follows the Mac across both switches to the router and server](docs/media/route.gif)

![Reported switch ports and the supporting path in the inspector](docs/media/switch-ports.png)

![Logical gateway, virtualization host and guest relationships](docs/media/logical.png)

![An inventory record with its source, timestamp and related devices](docs/media/inventory.png)

![Local address, route and adapter information](docs/media/interface.png)

![Opt-in printer and file-share advertisements](docs/media/network-services.png)

![Activity shows measured throughput alongside interface totals](docs/media/activity.png)

</details>

### Find the interruption

Enable **Activity → Enable replay** before reproducing a problem. Scrub up to 15 minutes of aggregate rates, route and link changes, hardware events and gaps. Data stays in memory. Recording is off by default. Pause, shorten retention or stop and clear it at any time. [Replay behavior](docs/replay.md) · [Interpreting counters](docs/telemetry.md)

![Simulated replay with an interruption, link renegotiation and reconnect aligned to the chart](docs/media/replay.png)

### Review hardware and network changes

Run **`./scripts/demo`** for the original Desk dock. Save a baseline, then simulate a keyboard-capable interface and a slower SSD. Review each finding separately. On real equipment, eject mounted drives before trying another port. PortPilot performs no drive benchmark or automatic remediation.

![A new keyboard-capable interface and slower storage connection compared with the approved dock](docs/media/security-review.png)

**Security** shows evidence, confidence, impact and the next check. **Timeline** groups nearby events without assuming a cause. Acknowledgment, maintenance, snooze and approval have different effects. Preview a [redacted PDF or JSON](docs/reports.md) before sharing. [Blackbox v1](docs/portpilot-events.md) remains a separate, user-selected file handoff.

<details>
<summary>Watch the hardware, incident and menu bar workflows</summary>

![Connecting an empty sample desk and inspecting the attached accessories](docs/media/identify.gif)

![Hardware topology showing a dock with storage, Ethernet and serial functions](docs/media/topology.png)

![Saving a dock baseline, seeing an unexpected keyboard interface and opening See changes](docs/media/hardware.gif)

![Port check records the path and link for a cable comparison](docs/media/port-comparison.png)

![Comparing the same environment across saved versions](docs/media/environments.png)

![Hardware, network path, approval and security review in one session](docs/media/overview.gif)

![Comparing a network baseline after changing the gateway, DNS, speed and switch port](docs/media/network.gif)

![Saved and current network fields shown side by side](docs/media/network-compare.png)

![Evidence for a new keyboard interface on the sample dock](docs/media/security.png)

![Bookmarking a finding, acknowledging it and following related events](docs/media/incident.gif)

![Timeline of hardware, infrastructure and network observations](docs/media/timeline.png)

![Menu bar popover showing the active route, link and attached USB devices](docs/media/menu-bar.png)

![Menu bar changes as the serial adapter disconnects and reconnects](docs/media/menu.gif)

</details>

## Privacy and removal

The monitor uses macOS metadata and local counters. No telemetry service, packet capture, network sweep, keystroke recording, volume-content inspection or privileged helper. Controller requests require your action. Home Assistant tokens can carry broader rights than the registry reads PortPilot uses. Review [security guidance](SECURITY.md) before adding a source.

History, addresses, device names, environment notes and saved reports are private **plaintext** in `~/Library/Application Support/PortPilot/`. Keychain stores the local matching key and optional profiles. Settings controls retention and history deletion. Saved references remain until deleted. Closing the window leaves the menu bar monitor running. **Quit** stops it.

To uninstall, turn off **Open PortPilot at login**, forget controller profiles, quit and move the app to the Trash. Delete the checkout if unneeded. For full data removal, remove the [local history folder](docs/network.md#what-stays-on-this-mac), PortPilot preferences, its `com.jpcc0.PortPilot` Keychain item named `local-matching`, and any exports you saved.

## Troubleshooting

| Symptom | Next check |
| --- | --- |
| Login switch unavailable | Open the copy in Applications and exit sample mode. If approval is pending, review Login Items in System Settings. |
| Check missed | Click the sidebar status to identify the source. Run **Refresh now** or read the expired controller report again. |
| Thunderbolt speed unknown | Check **System Information → Thunderbolt/USB4**. A port with no reported limit could still be the fastest. PortPilot can’t rank sockets on a downstream dock or measure actual file transfers. |
| Compiler or SDK missing | Run `xcode-select --install`, finish Apple's installer, then retry in a native Apple Silicon terminal. |
| Switch port unknown | Confirm the active interface, report age and source scope. A client list alone is insufficient. |
| Device missing | Check **Devices**, internal accessory visibility and hardware permission messages. Refresh after resolving access. |
| Local Network denied | Local settings remain available. Allow access in System Settings if appropriate, then restart optional browsing. |
| No comparable reading | Select the intended environment and reference. Reopen an authorized source for this connection. |
| History or Keychain warning | Unlock Keychain, check storage and back up unreadable files privately before recovery. |

## Development

```mermaid
flowchart LR
    Hardware[IOKit and Disk Arbitration] --> Journal[Hardware history]
    Mac[macOS routes and counters] --> Review[Scoped observations]
    Sources[Optional reports and APIs] --> Review
    Journal --> Cases[Evidence and incidents]
    Review --> Cases
    Cases --> Views[Window and menu bar]
    Cases --> Reports[Local reports]
```

```sh
./scripts/test
./scripts/test --live-check
./scripts/upgrade-test
./scripts/build release
.build/release/PortPilot.app/Contents/MacOS/PortPilot --smoke
./scripts/media
./scripts/media --check
./scripts/package
```

The direct Swift build uses Apple frameworks. `./scripts/media` needs a logged-in Mac and captures synthetic app windows. `./scripts/package` verifies the extracted bundle and writes the ZIP and checksum to `dist/`.

[Architecture](docs/architecture.md) · [Hardware sources](docs/live.md) · [Build and signing](docs/build.md) · [Verification checklist](docs/verification.md)

The next priorities are physical dock and controller compatibility testing, wider accessibility testing and a signed, notarized distribution. [Report a reproducible issue](https://github.com/jpcc0/PortPilot/issues) with synthetic examples. Keep private inventory out of public issues.
