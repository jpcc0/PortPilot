<img src="media/portpilot-icon.png" width="56" align="right" alt="PortPilot cable and connector icon">

# PortPilot in pictures

Every capture uses simulated data. Choose a still image for a closer look or open a short animation to watch the steps.

[Install PortPilot](../README.md#install-on-your-mac) · [Try the lab online](https://jpcc0.github.io/PortPilot/#lab) · [Keyboard shortcuts](https://jpcc0.github.io/PortPilot/#shortcuts)

## What changed?

Choose **Workspace → Try sample lab** or run `./scripts/demo --network`. In **Home Lab**, compare **Saved** and **Current**, then choose **Review changes**.

[![Simulated comparison of 1 Gb/s and 100 Mb/s Ethernet beside the reported move from Lab switch port 07 to 14](media/before-after.png)](media/before-after.png)

*macOS reports the speed change. The lab controller reports the port move. The USB link still reads 5 Gb/s.*

1. In [Connection](media/connection.png), select port **12**. The NAS stays selected as you switch readings. Select **14** in **Current** to inspect the Mac.
2. In the review, choose **Check again**. The link is still slow. Choose **Simulate fix**, then **Check again** to [see the recovery](media/recheck.png). [Watch the full comparison](media/portpilot.gif).
3. Choose **Office**. The same adapter has local readings, but there’s no switch report here. Return to **Home Lab** to continue. [Compare saved versions](media/environments.png).

On your Mac, **Save this setup** keeps a dated reference. Saving under the active setup’s name adds a version. A suggested match needs your decision. [How comparisons work](network.md#compare-and-verify)

## Keep readings current

Try **Simulate → Miss a network check**, then **Retry sample check**. The previous time stays visible while the current path is missing. A retry supplies a new reading. [Watch the retry](media/fresh.gif).

Check the [menu bar](media/menu-bar.png) with the main window closed. [Watch an adapter reconnect](media/menu.gif) or inspect the [Appearance and refresh settings](media/settings.png). In live mode, local changes, wake and the timer can trigger checks. You request switch reports and Thunderbolt readings separately.

[Automatic checks online](https://jpcc0.github.io/PortPilot/#monitor) · [Timing and expiry](monitoring.md) · [Hardware sources](live.md)

## Which Thunderbolt port should I use?

Try [the interactive example](https://jpcc0.github.io/PortPilot/#thunderbolt) or run `./scripts/demo --thunderbolt`. In the [simulated Mac](media/thunderbolt.png), the display has a 20 Gb/s link. Port 2 has the highest reported idle limit at 40 Gb/s. Port 3 has no reported limit.

Choose **Show a tie**, then **Reset sample**. Choose **Find a port**, wait for two matching initial readings and click **Check again** to simulate connecting an SSD. Use **Name this port…** to label the socket. Sample labels stay in memory. [Identify a socket on your Mac](live.md#match-a-socket-to-a-port-number)

## Follow the path

In **Home Lab → Inventory**, search for **Web service**. Select the [inventory record](media/inventory.png) and choose [**Trace to port**](media/trace.png) (⌘T). K3s reports placement on **Worker 2**. A user confirmed its link to **Pi 2**. The Lab controller independently reports **port 02**. Choose **Show port 02 on map** (⌘Return), then press Escape to return.

The following diagrams use the **Desk dock** sample (`./scripts/demo`), which has a different switch layout.

- In [Physical](media/network-topology.png), follow the dock and adapter to the switch. [Watch the route](media/route.gif) or [expand branches](media/expand.gif).
- Inspect [reported switch ports](media/switch-ports.png). Switch to [Logical](media/logical.png) for virtual machines and their hosts.
- Compare the [Mac’s settings](media/interface.png) with [advertised services](media/network-services.png). Live Bonjour browsing is optional. A missing advertisement can’t establish an outage.

[Follow a connection](network.md) · [Map controls and SVG export](topology.md) · [Inventory links](inventory.md) · [Switch map format](network.md#portpilot-map-format) · [Optional providers and permissions](providers.md)

## Find the interruption

In the lab, choose **Activity → Try replay**. Compare the [traffic chart](media/activity.png) with the [replay](media/replay.png). A blank interval means the rate is unknown. In live mode, choose **Enable replay** before the problem recurs. Up to 15 minutes of rates and events stay in memory until they expire or you clear them.

[Reading traffic counters](telemetry.md) · [Replay controls and limits](replay.md)

## Review hardware and network changes

Run `./scripts/demo`. In the **Desk dock** sample, click **Save baseline** at the bottom, then **Simulate changes** and **See changes**. Look separately at the new keyboard interface and slower SSD link. An approval records what you expect. It can’t authenticate hardware.

- [Watch the dock connect](media/identify.gif) · [Attached devices](media/topology.png) · [Watch the comparison](media/hardware.gif) · [Review both findings](media/security-review.png)
- [Compare cable paths](media/port-comparison.png) · [Watch a network change](media/network.gif) · [Compare network settings](media/network-compare.png)
- [Inspect evidence](media/security.png) · [Follow an incident](media/incident.gif) · [Timeline](media/timeline.png) · [Watch the full session](media/overview.gif)

On real equipment, eject mounted drives before moving cables. PortPilot runs no drive benchmark. Review a [PDF or JSON report](reports.md) before sharing. [Blackbox v1](portpilot-events.md) is a separate file you choose to save.

Help · [Appearance](https://jpcc0.github.io/PortPilot/help/#appearance) · [Ports](https://jpcc0.github.io/PortPilot/help/#ports) · [Changes](https://jpcc0.github.io/PortPilot/help/#changes) · [Trace a connection](https://jpcc0.github.io/PortPilot/help/#trace)
