# PortPilot

PortPilot follows a connection from your Mac through a USB dock to Ethernet, compares it with a saved baseline and shows which links have supporting evidence.

![PortPilot saves a simulated Desk dock, detects a new keyboard interface, opens See changes and compares the SSD’s 5 Gb/s and 480 Mb/s links](docs/media/portpilot.gif)

## Run it

On an Apple Silicon Mac with Apple Command Line Tools, run the following in Terminal.

```sh
git clone https://github.com/jpcc0/PortPilot.git
cd PortPilot
./scripts/setup
```

Already in the checkout? **`./scripts/setup`** builds, verifies and opens `.build/PortPilot.app`. No account, extra packages, administrator access or full Xcode installation is needed. The deployment target is macOS 13. Local runtime verification used macOS 26.5. See [build requirements and signing](docs/build.md).

## Follow a network connection

Select **Network topology** in the sidebar or press **⌘3**. Pick an interface to see its addresses, prefix, gateway, DNS and reported Ethernet link speed. If the Mac can associate that interface with a USB adapter, PortPilot shows the accessory path.

![Simulated PortPilot network following a switch uplink to the router and comparing connection changes](docs/media/network.gif)

- **Try sample network** shows a complete, simulated network. Follow port 24 to the core switch, open Services, save a sample baseline and simulate changes.
- **Browse with Bonjour** optionally lists advertised printers and file shares on active interfaces. Service visibility is separate from port assignments.
- **Read local LLDP** uses an existing local agent if available. **Open switch map** shows devices and uplinks in a compatible administrator export. An Ethernet cable alone cannot reveal every switch, device or physical port.
- **Save baseline** records a local reference. Select it later to compare the observed port, negotiated speed, gateway, DNS and service changes.

Read the [network guide and interchange format](docs/network.md) for source limitations, permissions, screenshots and troubleshooting.

## Try Desk dock

Run **`./scripts/demo`** or click **Explore sample dock**. The bottom strip labels the simulation. It has its own in-memory history and never opens a device.

1. Choose **Save baseline** in the bottom strip. Inspect the dock, Studio SSD, USB Ethernet and serial adapter.
2. Click **Simulate changes**, then **See changes**. The dock now reports a boot keyboard interface. Check whether the added input capability makes sense for this setup.
3. Select **Studio SSD → Port check**. Its reported link dropped from 5 Gb/s to 480 Mb/s. This is a separate performance observation. The app has not measured file transfer speed.
4. Use **Disconnect serial** and **Reconnect serial**. Select **Serial adapter → History → Export for Blackbox… → Latest reconnect**. Preview the two events and choose **Save a Copy…** for the [exact v1 fixture](docs/portpilot-events.md).
5. Choose **Exit sample** for live inventory. Any time spent away from a previous live session is an observation gap.

![Saved Desk dock arrangement with a USB controller, three downstream accessories, their reported link rates and the inspector](docs/media/topology.png)

## Review a real connection

Select a hub to review its branch, or select a single accessory. Expand the arrows to see functions, volumes and serial ports. Search by name, alias, vendor, class, model ID or port. In **Advanced evidence**, inspect the USB class triplets, source and observation times. Unique serials are masked. **Copy path** puts a serial path on the clipboard without opening the port.

After checking the functions, choose **Save baseline** and name the arrangement. On a later connection, **Compare** uses the last applicable approval. An amber finding calls for review. **Keep under review** leaves the baseline alone. **Approve this version** saves another snapshot. Open **History** to compare an older revision. The accessory actions menu also supports aliases, a one-hour mute, revocation and forgetting.

![Comparison of the dock's added keyboard capability and the SSD's lower negotiated link, with separate explanations and review actions](docs/media/security-review.png)

A familiar identifier is evidence for a possible match. Anyone can copy descriptors. A missing or reused serial can make a match uncertain. Approval is your local reference and cannot authenticate an accessory, block hardware or prevent keystrokes.

### Check a cable or port

**Eject mounted drives before moving anything.** In **Port check**, choose **Record A**, disconnect and wait for PortPilot to show the change. Switch one cable or port, reconnect and compare the path, link and missing functions. Confirm the matching device before labeling its observed route. Try the same cable directly on the Mac to isolate the hub, then swap only the cable. No drive write test runs.

![Port check compares Studio SSD on two paths and shows a change from 5 Gb/s to 480 Mb/s with safe handling guidance](docs/media/port-comparison.png)

A reported maximum describes capability. Link speed describes negotiation. Requested current describes a request. PortPilot measures neither throughput nor live power. Missing OS fields stay unavailable. A registry location cannot establish which side of a Mac you used.

### Keep an eye on changes

Click the port glyph for connected branches and recent changes. Click a row to inspect it. Closing the window leaves the monitor running. **Quit** stops it. **Travel mode** draws attention to unrecognized hardware and gives a summary on exit. It does not edit approvals. Use **Settings** to opt into notifications, show internal devices, set retention, launch at login or hide the menu count.

<img src="docs/media/menu-bar.png" width="350" alt="PortPilot menu popover showing the simulated dock and links to recent interface and speed changes">

| Shortcut | Action |
| --- | --- |
| ⌘1 / ⌘2 | Show PortPilot / switch tree and table |
| ⌘3 | Switch between Devices and Network |
| ⌘F / ⌘R | Search / refresh live inventory |
| ⌘S / ⌘K | Save a baseline / compare |
| ⌘I | Toggle the inspector on wide windows |
| ⌘, / ⌘Q | Settings / quit |

Use the arrow keys in the table and Return to open the selection. On narrow windows, find evidence below the main details.

## Privacy and limits

- The live monitor uses published IOKit and Disk Arbitration metadata. It does not read keystrokes, network traffic, file contents or serial data. There is no background upload, privileged helper, kernel extension or Full Disk Access requirement.
- Network configuration is read locally. Optional Bonjour browsing sends discovery queries for printers and file shares. Saved network baselines are separate plaintext preferences under Application Support. Delete them in Network → Compare.
- Live history is local. It includes accessory labels, volume metadata, observed routes and event times. A per-install Keychain key protects matching digests. See [storage and matching](docs/architecture.md). Set retention or delete history in Settings.
- [Incident PDF and JSON reports](docs/reports.md) omit names, paths, identifiers and host information by default. Check the preview, particularly if you include a note. [Export for Blackbox](docs/portpilot-events.md) saves a separate, minimal local file. Neither app requires the other.
- PortPilot follows registry ancestry. A physical dock can expose multiple independent branches. Thunderbolt associations, speed capabilities, internal markers, mounted volumes and driver-provided serial or network services depend on what macOS publishes. Brief events between scans can be missed. See [live sources and limits](docs/live.md).
- Eject is offered only for a clearly identified, mounted removable volume with no ambiguous siblings. It requires confirmation and never forces unmount. Use Finder if the control is unavailable. Wait for confirmation before unplugging.

## First-run help

| Symptom | What to do |
| --- | --- |
| Compiler or SDK missing | Run `xcode-select --install`, finish Apple's installer and rerun setup. Use a native arm64 terminal. |
| Downloaded ZIP will not open | Local builds are ad hoc signed. Use the source setup above and leave Gatekeeper enabled. |
| Nothing appears | Unlock the Mac, check macOS accessory permissions and press ⌘R. Try the sample. A charge-only cable cannot carry USB data. |
| History or Keychain warning | Unlock the login keychain, check free space and relaunch. A history read failure leaves the original file alone. |
| Notifications denied | Allow PortPilot in System Settings → Notifications, then enable notifications in the app. |

For reproducible issues, [open an issue](https://github.com/jpcc0/PortPilot/issues) with the macOS version, steps and synthetic examples. Keep private inventory out of public issues. See [security reporting](SECURITY.md).

## Build and verify

```sh
./scripts/test                 # synthetic suite
./scripts/test --live-check    # also compare local OS metadata
./scripts/media                # regenerate the simulated captures
./scripts/package              # verified ZIP and checksum in dist/
```

```mermaid
flowchart LR
  A[IOKit and Disk Arbitration] --> B[Settled snapshot]
  D[Desk dock fixture] --> C[Match and reconcile]
  B --> C
  C --> E[Local journal]
  E --> F[Compare with saved revision]
  F --> G[Window and menu]
  E --> H[User-selected export]
  N[Mac network settings] --> R[Network comparison]
  M[Optional service and switch evidence] --> R
  R --> G
```

See the [architecture](docs/architecture.md), [manual checks](docs/verification.md) and [CI, packaging and notarization guide](docs/build.md).

## Uninstall

Turn off launch at login, delete network baselines and accessory history if desired, then quit PortPilot. Remove the app and any copies you made. Remove `~/Library/Application Support/PortPilot` to erase remaining local history. To remove preferences, run `defaults delete com.jpcc0.PortPilot` after quitting. In Keychain Access, remove only the `com.jpcc0.PortPilot` item for `local-matching`. Separately delete any exports you saved. Build outputs live in this checkout’s `.build/` and `dist/`.
