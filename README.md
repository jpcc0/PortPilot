# PortPilot

PortPilot shows what’s connected to your Mac and what changed since you saved a working setup.

**Apple silicon · macOS 13 or later · Source only.** There’s no public app download.

## Install on your Mac

Press **Command–Space** to open Spotlight, type **Terminal** and press **Return**.

Run `xcode-select -p` to check for a selected tools folder. If [Apple’s Command Line Tools](https://developer.apple.com/xcode/resources/) are missing, run `xcode-select --install` separately. Apple’s installer may require administrator approval. **Finish Apple’s installer before continuing.**

[Already have the folder or app?](#existing-copies-and-upgrades) For a new installation, paste these lines **together** into Terminal and press **Return**.

```sh
git clone https://github.com/jpcc0/PortPilot.git &&
cd PortPilot &&
./scripts/setup --install
```

The commands download the source, build PortPilot on your Mac and install it at `~/Applications/PortPilot.app` in your home folder. Setup signs and verifies the app locally. This [ad hoc signature](docs/build.md#signing-for-distribution) detects changes to the build but can’t identify its author.

PortPilot opens **Connection**, showing your Mac’s default network route, local address and attached devices when available. If there’s no default route, check Wi-Fi or Ethernet and refresh. Reopen **PortPilot** through Spotlight. Login startup is off by default.

Press **⇧⌘P** for **Go to…**. Search for “fast port” or “appearance” and press Return. In [**Settings → Appearance**](https://jpcc0.github.io/PortPilot/help/#appearance), choose **Liquid Glass** or **Solid** and **System**, **Light** or **Dark**. **Restore defaults** returns to Liquid Glass and System. Older SDKs and systems use standard material. Reduce Transparency or Increase Contrast switches controls to solid backgrounds. Sample changes stay in memory.

<a name="use-real-equipment"></a>

## Check your dock in 60 seconds

**Is my dock still getting gigabit Ethernet?** [No dock? Try the lab.](#try-the-two-minute-lab)

1. In **Devices**, select the dock’s Ethernet adapter. In **Overview**, look for its interface name, such as `en8`. Choose that name in the [interface menu](docs/network.md#choose-an-interface) at the top left of **Workspace → Network** (⌥⌘2).
2. Return to **Connection** and choose **Current** if shown. Confirm **Inspecting** names that adapter, then read **Negotiated Ethernet** below the path. **1 Gb/s** is gigabit. **100 Mb/s** is one tenth of that. If the adapter or rate is missing, the speed is unknown. Use the menu bar reading only if **Default route** names the same adapter.
3. When everything works, choose **Connection → Save this setup**. Name it and click **Save**. Next time, compare **Saved** with **Current**.

<p align="center">
  <img src="docs/media/menu-bar.png" width="360" alt="Simulated Home Lab menu showing Ethernet en8 down from 1 Gb/s to 100 Mb/s"><br>
  <em>In this sample, Ethernet dropped from 1 Gb/s to 100 Mb/s. The adapter’s USB link stayed at 5 Gb/s. Neither measures download speed.</em>
</p>

## Try the two-minute lab

Choose **Workspace → Try sample lab** or run `./scripts/demo --network` from the project folder. The simulation runs in memory, isolated from live devices, credentials and history.

Choose **Review changes**. Ethernet dropped from 1 Gb/s to 100 Mb/s and the reported switch port changed from 07 to 14. The cause is unknown. Choose **Check again**, then **Simulate fix → Check again**. Look for **Recovered**. In **Inventory**, select **Web service** and press **⌘T** to [trace the reported path to port 02](https://jpcc0.github.io/PortPilot/help/#trace). **Use this Mac** resumes live readings.

[Try the lab online](https://jpcc0.github.io/PortPilot/#lab) · [See the comparison](docs/gallery.md#what-changed)

## Which Thunderbolt port should I use?

[**Workspace → Thunderbolt**](https://jpcc0.github.io/PortPilot/help/#ports) highlights idle Mac ports with the highest reported **Up to** speed. An unranked port could be faster. [Try the example](https://jpcc0.github.io/PortPilot/#thunderbolt) or [identify a socket](docs/live.md#match-a-socket-to-a-port-number).

## Keep readings current

[Local checks](docs/monitoring.md) run every 30 seconds by default, even with the window closed. **Quit PortPilot** stops monitoring. After a [missed check](docs/troubleshooting.md#check-missed), the last good reading is historical. Only fresh, comparable readings can confirm a fix.

For optional startup at sign-in, enable **PortPilot → Settings → Open PortPilot at login** in the installed app. For a first install only, you can request this with `./scripts/setup --install --login`. Choose **Login Items…** to review pending approval.

## Existing copies and upgrades

- **Source folder only?** [Open it in Terminal](docs/troubleshooting.md#portpilot-already-exists). Run `./scripts/setup --install` once or `./scripts/setup` without installing.
- **Already installed?** Quit PortPilot, back up your history and [review newer source](docs/troubleshooting.md#update-an-existing-copy). Run `./scripts/setup --upgrade` from the updated folder. It requires a higher build number and the same or a newer version. Use `./scripts/setup` to try checkout changes without replacing the installed copy.

## Troubleshooting

- [Terminal can’t find the tools](docs/troubleshooting.md#missing-build-tools)
- [Login is unavailable](docs/troubleshooting.md#login-is-unavailable)
- [Switch port unknown](docs/troubleshooting.md#switch-port-unknown)

[More fixes](docs/troubleshooting.md) · [Search Help](https://jpcc0.github.io/PortPilot/help/) · [Illustrated guide](https://jpcc0.github.io/PortPilot/)

## Privacy and removal

PortPilot reads local device details and traffic counters. It doesn’t capture packets, record keystrokes or send telemetry. Bonjour browsing and [controller reads](docs/providers.md) require your action. Keychain holds the matching key and saved provider credentials.

History, including names, addresses, notes and saved reports, is **plaintext** in `~/Library/Application Support/PortPilot/`. **Settings → Local history** controls retention. Saved versions stay until deleted. Check [exports](docs/reports.md) before sharing.

To uninstall, disable login startup, forget saved profiles in **Sources**, quit and trash the app. History, preferences, the matching key, any remaining provider credentials and exports stay on your Mac. [Remove those separately](docs/troubleshooting.md#remove-local-data).

## Gallery

<a name="follow-the-path"></a>[Follow the path](docs/gallery.md#follow-the-path) · <a name="find-the-interruption"></a>[Find an interruption](docs/gallery.md#find-the-interruption) · <a name="review-hardware-and-network-changes"></a>[Review changes](docs/gallery.md#review-hardware-and-network-changes)

## Development

`./scripts/build` uses `swiftc` directly. `./scripts/test` runs synthetic checks. The [packaging workflow](.github/workflows/package.yml) produces a CI artifact only.

[Build and signing](docs/build.md) · [Verification](docs/verification.md) · [Architecture](docs/architecture.md) · [Security](SECURITY.md) · [Report an issue with simulated data](https://github.com/jpcc0/PortPilot/issues)
