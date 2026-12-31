# Live inventory

## Keep readings current

PortPilot starts with live monitoring. If you’re in the sample lab, choose **Use this Mac** to resume. Open **PortPilot → Settings** (⌘,) and find **Startup and monitoring**.

- **Open PortPilot at login** asks macOS to start the installed app when you sign in. For a first install from source, quit the running copy and run `./scripts/setup --install --login` from the project folder to install and request this in one step. If approval is pending, use **Login Items…** to check System Settings. See the [login setup guide](build.md#start-at-login).
- **Refresh this Mac** sets the interval for a local hardware and network check. The default is **30 seconds**. Choose 15 seconds for quicker updates, or 1 or 5 minutes for less frequent checks. Device and network events still trigger earlier readings.
- Close the window to keep the menu bar monitor running. **Quit** stops it. Sample mode uses simulated observations and leaves live monitoring off.

On wake, PortPilot requests new readings. Opening the menu bar popover or returning to the window also requests a check if the last readings are over three seconds old. In **Devices**, press **⌘R** to refresh manually.

If a check fails or a reading outlives the selected interval by more than ten seconds, PortPilot treats it as last known. It retries automatically. A missed check cannot prove a disconnect, a recovery or a return to the approved setup. When troubleshooting, check the time and source of the affected reading. An automatic local check never calls a controller or LLDP agent. To verify a switch port, request fresh [network evidence](network.md).

## Thunderbolt ports

Open **Workspace → Thunderbolt** (⌥⌘9) to request a snapshot from **System Information → Thunderbolt/USB4**. PortPilot runs `system_profiler` locally for the Thunderbolt report when you open this view, choose **Find a port** or click **Check again**. The automatic refresh timer skips this report. Check again after changing connections.

### Compare speeds

[Try the example online](https://jpcc0.github.io/PortPilot/#thunderbolt) or run `./scripts/demo --thunderbolt` from the checkout. The simulated Mac starts with three ports.

| Reading | What it tells you |
| --- | --- |
| Port 1 · 20 Gb/s link | The display has a 20 Gb/s link. This reading alone can’t tell you the port’s maximum. |
| Port 2 · Up to 40 Gb/s | This is the highest reported limit among idle ports. All ports tied for the highest reported limit are highlighted. |
| Port 3 · Limit unknown | macOS reports no limit here. This port could be just as fast or faster. |

Choose **Show a tie** to see ports 2 and 3 share the top spot. **Reset sample** restores the original readings.

An idle port has no reported Thunderbolt connection. Check the socket for a USB device or charging cable before using it. PortPilot compares only the Mac’s own ports. It can’t rank sockets on a downstream dock. File transfer speeds also depend on the cable, accessory and workload. PortPilot runs no benchmark.

### Match a socket to a port number

On some Macs, a [model hint](../Sources/ThunderboltGuide.swift) identifies which sockets support Thunderbolt. For example, the hint for an M4 Mac mini points to the three rear ports and identifies the two front ports as USB only. Hints also cover selected Mac Studio, iMac, MacBook Air and MacBook Pro models. Bus numbers alone don’t indicate left, right, front or back.

1. Leave the socket you want to identify empty. Eject any mounted drives before disconnecting them.
2. Choose **Find a port** and wait for two matching initial readings. Leave all connections unchanged until **Connect one Thunderbolt device** appears.
3. Plug one Thunderbolt device directly into that socket with a Thunderbolt cable. Leave the other connections alone and choose **Check again**. In the sample lab, this step simulates connecting an SSD.
4. When exactly one port changes from idle to connected, choose **Name this port…**, enter a location such as **Rear center** and click **Save**. The app stores the label locally against the reported port and bus. Sample labels stay in memory.

Use the pencil on a port’s row to edit or remove its label.

If there’s no new link, check the device and cable, wait a moment and try **Check again**. If several connections change or the port list is incomplete, leave the test socket empty and choose **Retry**. A failed or ambiguous check can’t assign a label.

## How hardware changes are observed

The app listens for IOKit service arrivals and terminations and Disk Arbitration changes. A dock can expose its interfaces one after another. PortPilot waits for 600 ms of quiet and caps that wait at two seconds per burst. Manual and scheduled checks join a pending scan without delaying it. If a connection change interrupts the registry scan, the worker waits for the next quiet period and tries once more.

A successful scan with no matching USB devices is a valid empty reading. A failed scan leaves the previous observation time intact. If Disk Arbitration is unavailable, check whether the launch environment restricts system services and retry. No administrator helper or Full Disk Access grant is required.

## What the fields mean

| Evidence | Interpretation |
| --- | --- |
| USB host device | One registry service. Separate upstream services may belong to one physical enclosure. PortPilot keeps those branches separate when macOS supplies no reliable association. |
| Controller and route | USB bus from the high byte of the reported location ID, followed by the full location in the inspector. A change can mean a new port or hub. The number alone cannot identify a physical connector. |
| Parent and interfaces | The nearest accessory ancestor on the IOService plane. A composite device can own several interfaces. A keyboard plugged into a hub is a separate child. |
| Interface triplet | Hexadecimal USB class, subclass and protocol. A boot keyboard reports 03/01/01. HID usage page 01 with usage 06 also supports keyboard capability. A product name or generic HID class alone is insufficient. |
| Link | The IOUSBHostFamily `USBSpeed` value describes the negotiated link. A USB version alone cannot establish a device maximum or a file transfer rate. |
| Current | If macOS supplies `bMaxPower` and the negotiated speed, the request uses 2 mA units through high speed and 8 mA units at SuperSpeed and above. Host budgets, allocations and instantaneous consumption are separate quantities. |
| Volume | Disk Arbitration's mount, filesystem, media and removable fields. A cached kernel mount table supplies available space when the BSD device matches. Unmounted media may have only a reported size. No directory or file is read. |
| Serial or network | BSD callout and dial-in paths or network interface names under the accessory. Copying a path only updates the local clipboard. Renumbering alone does not count as a capability change. Some devices need drivers before these services appear. |
| Thunderbolt | A downstream switch requires a nonzero reported depth. Associations require actual registry ancestry. USB4, tunneled devices and some virtual volumes may have no usable link to their physical parent. |

Live serials are bounded before display or matching. The matching digest uses the original UTF-8 bytes to keep different strings distinct even when their display forms coincide. All-zero and common placeholder serials contribute no matching digest.

Internal devices are hidden by default when macOS supplies an internal-device marker. Functions with no matching accessory ancestor are omitted. A service that disappears and returns between settled scans can be recognized by a changed registry entry. In this case the disconnect and reconnect share the reconciliation time. The monitor cannot reconstruct connections that began and ended entirely between observations. Sleep, a previous process exit and an unavailable inventory create observation gaps.

## Optional eject

PortPilot offers eject only when macOS identifies a single mounted, removable volume on an external ejectable disk. It checks for a unique display name among mounted accessories and refuses ambiguous layouts, including additional partitions. Many SSDs, multi-volume drives and devices with incomplete metadata will require Finder. Eject is unavailable in the sample.

After explicit confirmation, PortPilot collects a fresh inventory and checks the accessory, route, volume and live registry entry. The temporary media identifier is excluded from saved history. Disk Arbitration first receives a standard unmount request for that volume alone. A busy disk or a denied request stops the operation. Close open files and wait for transfers to finish before retrying. After a successful unmount, PortPilot verifies the volume and whole-disk identities and their unmounted state before requesting ejection. If that step fails, check Finder before unplugging. There is no forced unmount or automatic retry.

Automated tests use a simulated disk driver to cover replacement, ambiguity, busy responses, partial failure and normal completion. They check both request options. No test attempts to eject attached equipment.

## Read-only cross-check

Run `./scripts/test --live-check` on a Mac with stable connections. This opt-in test compares current USB metadata with a single in-memory `ioreg` property list. It checks service count, registry IDs, vendor and product IDs, locations, names and independent link-rate values when present. It also exercises refresh bursts, stop/start cycles and observer teardown. A physical connection change while the two snapshots are being taken can invalidate the comparison. Wait until enumeration settles and retry.

The regular test path uses synthetic descriptors and checks successful empty results, denied Disk Arbitration access, delayed reads across a simulated sleep boundary, deadline handling and recovery. The live test establishes that the current machine's metadata agrees with the registry. It does not exercise physical unplugging, a system sleep transition, a busy drive or every possible hardware class. Eject mounted drives in Finder before moving a cable. Keep real inventory and logs out of the repository.
