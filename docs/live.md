# Live inventory

PortPilot starts one serial worker for the live session. The worker registers IOKit service arrival and termination notifications and Disk Arbitration callbacks for appearance, disappearance and changes to disk descriptions. It drains the registration iterators to arm them, then collects a snapshot after 600 ms of quiet. A burst resets that delay. Refresh and wake use the same worker. Entering the sample or quitting retires the callbacks, releases iterators and destroys the notification port.

A failed scan is reported as an error. It cannot become a successful scan with zero devices. If Disk Arbitration is inaccessible, check whether the launch environment restricts system services and retry. No administrator helper or Full Disk Access grant is required.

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

The regular test path uses synthetic descriptors and simulates a denied Disk Arbitration session. The live test establishes that the current machine's metadata agrees with the registry. It does not exercise physical unplugging, a system sleep transition, a busy drive or every possible hardware class. Eject mounted drives in Finder before moving a cable. Keep real inventory and logs out of the repository.
