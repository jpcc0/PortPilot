# Troubleshooting PortPilot

[First install](../README.md#install-on-your-mac) · [Existing copy](#update-an-existing-copy) · [Readings](#check-missed) · [Data removal](#remove-local-data)

## Missing build tools

Check **Apple menu → About This Mac** for an Apple silicon chip and macOS 13 or later. Open Terminal with Spotlight. Use a native Apple silicon session if the build reports Rosetta.

If Git, the compiler or the SDK is missing, run `xcode-select --install` by itself. Finish Apple’s installer, including any approval prompts, before retrying. Full Xcode is optional. Older tools may need updating to Apple Swift 5.8 or later and a macOS 13 or newer SDK. [Build requirements and Xcode selection](build.md#local-build)

## PortPilot already exists

- **Terminal says the folder exists.** If you recognize it as your PortPilot checkout, skip the clone. Type `cd` followed by a space, drag that folder from Finder into Terminal and press Return. Run `ls scripts/setup`. If you see “No such file”, check that you opened the folder containing the source.
- **Setup found an installed app.** It leaves that app in place. Reopen it in Spotlight or run `open ~/Applications/PortPilot.app`. Use the [upgrade steps](#update-an-existing-copy) to replace an older local build.

## A packaged build won’t open

Leave Gatekeeper enabled. Build from [trusted source](../README.md#install-on-your-mac). Both local builds and the manual [packaging workflow](build.md#github-actions) use an ad hoc signature. The workflow produces a test artifact with no notarization ticket.

## Update an existing copy

1. Choose **PortPilot → Quit PortPilot**. Back up `~/Library/Application Support/PortPilot/` privately.
2. In the source folder, run `git status --short --branch`. If you have local edits, untracked files or your own branch, skip the pull below. Inspect `git diff` and `git diff --cached`, and preserve your work before updating. To test the current checkout, run `./scripts/setup`.
3. For a clean, unmodified clone tracking this project’s `origin/main`, run `git pull --ff-only`. If Git refuses, stop and inspect the differences. Review the updated source and scripts before building.
4. For a copy installed by setup, run `./scripts/setup --upgrade` from the reviewed source. If you only run from the checkout, use `./scripts/setup`. It builds and opens the working copy without replacing your installed app.

An upgrade requires a higher build number and the same or a newer version. It checks both apps, refuses links and running installations, and tests the new copy before swapping. A change to the source alone may leave the build number unchanged. [Version checks, backup and rollback](build.md#upgrade-a-local-installation)

## Login is unavailable

The sample disables login changes. Appearance previews stay in memory. Choose **Use this Mac** to return to live readings. Quit development copies and open `~/Applications/PortPilot.app`. In **PortPilot → Settings**, turn on **Open PortPilot at login**. For **Approval required**, choose **Login Items…** and review the request in System Settings. Check the switch again. At sign-in, look for the port icon in the menu bar.

For a first install with startup requested, use `./scripts/setup --install --login` in place of the normal install command. [Check login status](build.md#start-at-login)

## Check missed

Click the status at the bottom of the sidebar. Under **Last successful checks**, look at **Devices** and **Network** separately. Choose **Refresh now** or wait for the automatic retry. A last known value can’t confirm a disconnect or recovery. **Settings → Refresh this Mac** changes the interval. [How readings expire](monitoring.md#when-a-value-is-missing)

## Switch port unknown

Check the selected connection and report time. A client list or IP address alone can’t identify a socket. An unmanaged switch may never supply one. You can still check the Mac’s local address and link speed.

With permission, use **Sources** to read the controller again, **Import report…** for an updated map, or **Read local LLDP** for an existing neighbor service. Reports older than 15 minutes drop out of current comparisons. **Refresh now** and **Check again** never contact a controller. [Port evidence and manual labels](network.md#find-a-port)

Before adding a provider, review [its permissions](providers.md). Use the least access available. Home Assistant tokens can grant broader powers than the registry reads PortPilot uses. [Import a sanitized file instead](providers.md#import-without-a-token).

## No comparable reading

In **Saved versions**, select the right environment and reference. Choose **Use this version** if it isn’t already active. If you have no reference yet, use **Connection → Save this setup** when everything works.

**Saved** is a dated reference. Compare the same interface and request any missing report from the same source. Open **Changes**, select **Current** and choose **Check again**. **Unverified** means the app still lacks a comparable reading. [Compare and verify](network.md#compare-and-verify)

## Thunderbolt speed unavailable

Check **System Information → Thunderbolt/USB4**. A connected device’s speed can reflect its cable or the device itself. An idle port with no reported limit could be faster than the highlighted ports. PortPilot can’t rank sockets on a downstream dock or measure file transfers. [Compare ports and identify a socket](live.md#thunderbolt-ports)

## Device missing

Check **Devices** and any hardware access message. For built-in hardware, check **Settings → Include internal accessories**. Refresh after resolving access. A failed check can leave older entries visible.

## Local Network access denied

Local settings remain available. If you want to browse advertised printers or shares, review Local Network access in System Settings, then restart **Services → Browse with Bonjour**. A missing advertisement can’t prove a device is offline. [Optional sources](network.md#find-a-port)

## History or Keychain warning

Check free space and folder permissions. Back up unreadable files privately, including recovery copies, before attempting repairs. New observations may be temporary. If Keychain is locked, unlock it and relaunch. Without the matching key, serial matching is off. [Storage and recovery](architecture.md#local-storage-and-deletion)

## Remove local data

Moving the app to the Trash leaves [local data](network.md#what-stays-on-this-mac) on your Mac. Keep anything you need before deleting it.

1. In **Settings**, turn off **Open PortPilot at login** or choose **Remove login request** if pending. **Local history → Delete history…** clears observations and saved setups. Connected devices can appear again while monitoring runs.
2. For each provider in **Sources**, choose **Find saved profiles → Load profile**, select a saved profile, then **Forget…** and confirm. Repeat for each profile. This removes its Keychain credential, leaving previous reports intact. Revoke unused credentials with the provider too.
3. Choose **Quit PortPilot**. Move `~/Applications/PortPilot.app` to the Trash. The source folder is separate. Check for your own work before discarding it.
4. In Finder, use **Go → Go to Folder…** to locate `~/Library/Application Support/PortPilot/`. To clear remaining journals and recovery copies, remove just that PortPilot folder. To delete PortPilot’s preferences as well, run `defaults delete com.jpcc0.PortPilot` in Terminal while the app is closed.
5. In Keychain Access, remove PortPilot’s `local-matching` item under `com.jpcc0.PortPilot`. If the app was removed before you forgot profiles, check for its provider entries under `com.jpcc0.PortPilot.inventory.v1`. Remove only confirmed PortPilot items.
6. Review [exports](reports.md), diagrams and backups at the locations you chose. Clearing history leaves those files intact.

## Get help

[Report a reproducible issue](https://github.com/jpcc0/PortPilot/issues) with the version, macOS version, steps and simulated examples. Keep real names, addresses, reports and credentials private. [Report a security concern privately](../SECURITY.md).

Help · [Install](https://jpcc0.github.io/PortPilot/help/#install) · [First run](https://jpcc0.github.io/PortPilot/help/#first-run) · [Troubleshooting](https://jpcc0.github.io/PortPilot/help/#troubleshooting) · [Updates](https://jpcc0.github.io/PortPilot/help/#updates) · [Privacy](https://jpcc0.github.io/PortPilot/help/#privacy) · [Removal](https://jpcc0.github.io/PortPilot/help/#remove)
