<img src="docs/media/portpilot-icon.png" width="88" align="right" alt="PortPilot connector icon">

# PortPilot

See what’s plugged into your Mac, follow the connection to your network, and find out what changed since your last visit.

![PortPilot saves a Desk dock baseline, spots a new keyboard interface, opens See changes and compares an SSD link before and after](docs/media/portpilot.gif)

## Get started

On an Apple Silicon Mac with Apple Command Line Tools, open Terminal and run

```sh
git clone https://github.com/jpcc0/PortPilot.git
cd PortPilot
./scripts/setup
```

Already have the source? Run **`./scripts/setup`** inside the folder to build and open PortPilot. To keep a copy in your own Applications folder, run **`./scripts/setup --install`** or open **Install.command** in a trusted checkout. No account, package manager, admin password or full Xcode installation is required.

PortPilot targets **macOS 13 and later**. Local testing used **macOS 26.5**. Builds are ad hoc signed. [Requirements, verification and signing](docs/build.md)

## What am I connected to?

Open **Network topology** to see the route from your Mac through a dock and an Ethernet adapter. Switch ports appear when a network source supplies them. Click a device to trace its path, select a port to follow the next link, or search by name, IP or port. Turn off **Accessories** to focus on the network.

![Physical sample map showing a Mac, dock, SSD, serial adapter, Ethernet, two switches, router, four Pi boards, access point, printer, NAS and Proxmox host](docs/media/network-topology.png)

**Try the entire lab without connecting any equipment.** Run `./scripts/demo --network` or choose **Try sample network**. The simulation is labeled throughout and uses separate, in-memory history.

1. Select **Studio switch** and open **View ports** if the inspector is hidden. Follow **24** to the core switch, then **08** to the router. Fold a branch with its chevron. Press **⌘0** to fit.
2. Switch to **Logical** to find the gateway, a virtual machine and Kubernetes. Choose **Interface** to check addresses, DNS and link negotiation. **Activity** shows receive and transmit rates over time.
3. Choose **Save sample baseline** and **Simulate changes**. Compare a slower link, a new gateway, DNS, the reported switch port and a missing printer advertisement. Try **Restore sample** or use **Simulate** to change one condition at a time.

![Selecting a core switch shows its port assignments, upstream route and reported evidence](docs/media/switch-ports.png)

### How far can it see on my network?

| Source | What you can learn |
| --- | --- |
| Mac alone | Active interfaces, addresses, prefixes, routes, DNS, available DHCP and link details, local counters, and USB parents where macOS provides an association. |
| Services → Browse with Bonjour | Advertised printers and file shares on active links. Discovery is optional. A service advertisement cannot establish a cable route. |
| Add source | Import a [JSON map](docs/network.md), read a local LLDP agent’s neighbor report, or label an unmanaged switch yourself. Manual and inferred relationships are identified. |
| Controllers | Read a snapshot from an authorized UniFi, Cisco Meraki, MikroTik, TP-Link Omada, Aruba Central, Proxmox VE or Tailscale deployment. [Setup, API coverage and limits](docs/providers.md) |

Plugging into a switch alone won't reveal every other client or the next switch. Equipment can be silent, behind another bridge, or outside the scope of a report. PortPilot leaves unsupported connections out of the path. The diagram represents the available evidence at a point in time. [Explore the map](docs/topology.md) · [Understand the measurements](docs/telemetry.md)

## What changed?

Start in **Devices** for real hardware, or run **`./scripts/demo`** for the sample Desk dock. Check the listed functions and choose **Save baseline**. In the sample, select **Simulate changes → See changes**. An added keyboard interface deserves a different response from a slower SSD. Check for an expected keyboard before approving the new version. For the SSD, safely eject mounted media before changing one cable or port at a time.

![Desk dock with three attached accessories in the Devices workspace](docs/media/topology.png)

| Hardware comparison | Network comparison |
| --- | --- |
| ![A newly reported keyboard interface and a slower SSD link appear separately](docs/media/security-review.png) | ![Saved and current Ethernet, gateway, DNS, switch port and printer visibility](docs/media/network-compare.png) |

**Security** combines findings with their time, before and after values, supporting evidence, confidence and suggested action. Acknowledge a finding to record a review. Approving a version is a separate decision. Open **Identities** for accessory history or **Firmware** for reported versions and available vendor references.

![Security workspace showing evidence and a recommended check for an unexpected keyboard interface](docs/media/security.png)

**Environments** saves the current hardware and selected network together. Name a setup, add a private note, and save a new version after intentional changes. A likely match is a suggestion. **Timeline** lets you filter, bookmark and annotate hardware and network events, then preview a redacted [PDF or JSON report](docs/reports.md). The optional [Blackbox v1 handoff](docs/portpilot-events.md) stays a separate, user-selected file.

| Saved environment | Unified timeline |
| --- | --- |
| ![A saved lab and changes to the current connection](docs/media/environments.png) | ![Events from the network and dock together with an inspectable DNS change](docs/media/timeline.png) |

### Watch the workflows

All captures use the running Mac app with simulated data.

<details>
<summary>Explore the eight demos</summary>

#### Connect a dock
![The empty sample fills with a dock and three recognized accessories](docs/media/identify.gif)

#### Expand the map
![The access and core switches unfold before switching to virtual guests](docs/media/expand.gif)

#### Follow the cable
![Selecting the Mac, access switch, core, router and server highlights each path](docs/media/route.gif)

#### Compare a network
![Interface and activity, then a baseline, five changes and their restoration](docs/media/network.gif)

#### Investigate a finding
![Bookmark and acknowledge a keyboard finding, then inspect its timeline](docs/media/incident.gif)

#### Use the menu bar
![Menu bar popover follows the dock and its serial adapter during a reconnect](docs/media/menu.gif)

#### Walk through PortPilot
![From the Desk dock through the network to a Security finding](docs/media/overview.gif)

[Return to the keyboard and SSD comparison](#portpilot)

</details>

<details>
<summary>More screenshots</summary>

![Logical diagram with virtual guests and gateway](docs/media/logical.png)
![Interface configuration and USB association](docs/media/interface.png)
![Traffic chart showing separate throughput and negotiated rates](docs/media/activity.png)
![Simulated file sharing and printer advertisements](docs/media/network-services.png)
![Port comparison for an SSD after a route and speed change](docs/media/port-comparison.png)
<img src="docs/media/menu-bar.png" width="350" alt="PortPilot menu bar popover with connected accessories and recent changes">

</details>

## Everyday use

- **Hardware** includes USB hubs and composite devices, external storage, input, audio, cameras, USB Ethernet, serial adapters and available Thunderbolt associations. Support depends on drivers and the metadata supplied by macOS. [Hardware field guide](docs/live.md)
- **Measurements** separate the USB connection, Ethernet negotiation and actual interface byte rates. A power request is a descriptor. Queue drops and errors are local counters. None of these readings measures live USB wattage or end-to-end packet loss.
- **Navigation** uses ⌥⌘1 through ⌥⌘5 for Devices, Network, Security, Environments and Timeline. Press ⌘F for search where available, ⌘I for the inspector, ⌘, for Settings and ⌘Q to quit. The menu bar remains available when the window closes. Travel mode, notifications, review counts and login startup are optional.
- **Controllers** are opt-in. Choose a provider, save a scoped read-only credential in Keychain, select **Read inventory**, inspect the returned data and choose **Open in Topology**. Verify the client before attaching it to your Mac. The adapters were tested against offline fixtures. Real versions, permissions and API availability vary.

## Privacy and safety

Passive monitoring reads local OS metadata. PortPilot does not collect keystrokes, inspect volume contents, intercept packets, scan subnets, enforce device policy or upload inventory in the background. Optional Bonjour uses local discovery. Controller reads contact the configured service over HTTPS on request. Safe eject requires explicit confirmation and a uniquely identified removable volume.

History is **local plaintext** under `~/Library/Application Support/PortPilot/`. Observations can include paths through the hardware tree, device names, IP addresses, DNS, selected infrastructure reports, service names and notes. Keychain holds the matching key and configured credentials. Saved baselines and environments are retained until deleted. **Settings → Delete history** clears local history and saved versions. Remove controller credentials separately with **Forget**. Review reports and diagrams before sharing them. Even redacted relationships and timestamps can identify a setup.

Identifiers can be copied. Approval records a preference and cannot establish authenticity, stop keystrokes or certify a device. [Data storage and architecture](docs/architecture.md) · [Report a security issue privately](SECURITY.md)

## Troubleshooting and removal

| Symptom | What to try |
| --- | --- |
| Compiler or SDK missing | Run `xcode-select --install`, finish Apple's installer, then rerun setup in a native Apple Silicon terminal. |
| Downloaded app will not launch | Build from trusted source locally. Keep Gatekeeper enabled. The ZIP has no Developer ID signature or notarization ticket. |
| Empty inventory or short map | Connect an external device, refresh and check its driver. Select the active interface. Choose **Add source** for upstream switch information. |
| Bonjour empty or denied | Check Local Network access in System Settings, then start a new browse. Some networks restrict multicast. |
| Missing controller data | Check the HTTPS origin, trusted certificate, provider version, read scope and token expiration. Try a current JSON map. |
| Keychain or history warning | Unlock the login keychain, check local storage and relaunch. Back up unreadable files privately before attempting recovery. |

To uninstall, turn off login startup, forget saved controller profiles, quit and move the app to the Trash. Remove the checkout if no longer needed. To erase remaining data, remove the PortPilot Application Support folder, the `com.jpcc0.PortPilot` preferences and the matching Keychain item named `local-matching` for that service. Separately remove exported copies you created.

## Build and contribute

```sh
./scripts/test
./scripts/test --live-check
PORTPILOT_VERIFY_LAUNCH=1 ./scripts/setup
./scripts/media
./scripts/package
```

The local package and SHA-256 file go to `dist/`. [Build, manual Actions packaging and signing](docs/build.md) · [Verification checklist](docs/verification.md) · [Synthetic fixture](Tests/Fixtures/portpilot.events.ndjson)

```mermaid
flowchart LR
  USB[IOKit and Disk Arbitration] --> J[Accessory journal]
  OS[Interface settings and counters] --> N[Network snapshots]
  MAP[Optional reports and providers] --> N
  J --> R[Comparison and incident history]
  N --> R
  R --> UI[SwiftUI workspaces and menu bar]
  UI --> E[User-selected local exports]
```

**Roadmap** — broaden physical dock and switch testing, validate more controller versions, and prepare a Developer ID signed and notarized distribution path. [Report reproducible issues](https://github.com/jpcc0/PortPilot/issues) with synthetic examples and your macOS version. Keep real inventory and credentials private.
