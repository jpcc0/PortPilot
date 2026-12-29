# Release verification

Use a logged-in Apple Silicon Mac. Keep private output in an ignored directory. Run from the repository root. No step requires another app or a fixed network port.

## Repeatable checks

- [ ] Start from a clean checkout. Run `./scripts/setup` twice, then quit. Run `./scripts/demo`. For short-lived automated launch checks, set `PORTPILOT_VERIFY_LAUNCH=1` for each command. This opens the normal app using in-memory history, checks the window and closes it after three seconds.
- [ ] Run `./scripts/test`. This covers matching, topology, spoofable descriptors, gaps, approval immutability, workflows, port checks, storms, notification deduplication, denied sessions, simulated eject, PDF redaction and Blackbox round trips.
- [ ] Run `./scripts/test --live-check` with stable connections. It compares live IOKit metadata with one in-memory OS registry dump and checks observer counts during refresh bursts, restarts and teardown. It never detaches a device.
- [ ] In the sample, save the baseline and simulate changes. Verify separate findings for keyboard capability, SSD negotiation and the route. Review the saved arrangement and choose **Keep under review**. Approve a new version and compare the older revision in History. Revoke, then forget. Confirm live history is unaffected.
- [ ] Disconnect and reconnect the sample serial adapter. Export its latest reconnect. Compare the chosen file with `cmp Tests/Fixtures/portpilot.events.ndjson /path/to/portpilot.events.ndjson`. Export all devices too. Inspect aliases, timestamps and classes. Review both report previews with and without notes.
- [ ] Run `./scripts/media`. Review the 15 PNGs and eight looping GIFs, including the icon, topology and network comparison. Decode the first, middle and last frames of each GIF. Check the dark and narrow captures in `.build/`. No other windows, user settings or real inventory belong in the published images.
- [ ] Run `./scripts/package`. Check the extracted signature, smoke test and checksum output. Check archive contents for the app bundle only. Confirm the [Actions jobs](build.md) on the intended commit.

## Network checks

- [ ] Open Network with ⌘3. In sample mode, follow the uplink to the core switch, inspect the router, open Services, save a baseline, simulate changes and verify five changes. Check both appearances and the narrow capture.
- [ ] On your own Mac check the correct Ethernet adapter against System Settings. Switch between Wi-Fi and Ethernet. Confirm that the USB link rate and Ethernet speed remain separate. Check the unavailable states with no LLDP daemon and no imported map.
- [ ] On an authorized network test opt-in Bonjour, denial, stopping the browser and lack of advertisements. Import a compatible export, a map for another address and an expired report. Confirm that missing evidence is not a new finding. Save, reload and delete a network baseline without changing hardware approvals.

- [ ] Run `./scripts/demo --network`. Toggle Accessories. Check that the SSD and serial adapter share the dock without becoming switch clients. Follow port 24 to the core, fold and reopen the switch, search for a Pi, then inspect the USB branch. Try a wheel, trackpad, ⌘F and ⌘0. Check both SVG modes for labels and valid XML.
- [ ] Save an environment. Use **Simulate** to move the switch port, change the VLAN, change DNS, take an AP offline and restore the original network. Check a device with an uncertain match. Confirm changes never change saved references.
- [ ] In Security, inspect the evidence for a changed network field and a new keyboard. Bookmark, acknowledge and reopen an item. Add a private note and check the redacted PDF and JSON previews. Verify time-range, priority, bookmark and text filters.
- [ ] Use read-only profiles in an authorized lab. Check TLS errors, scoped inventory, layer selection, firmware and port semantics against the controller. Confirm key removal, cancellation and no requests during sample use. Never attach a real payload to a public issue.
- [ ] Run `./scripts/setup --install` with a temporary HOME inside the checkout. Confirm a verified arm64 application starts and a second install refuses to overwrite it. Confirm an existing copy is unchanged.

## Hands-on checks

- [ ] Try the smallest window and a desktop width in light and dark appearances. Test a very long accessory alias, large capacities and missing fields. Verify reduced motion, keyboard navigation, VoiceOver names and focus order, table selection, inspector collapse and clipboard content.
- [ ] On suitable equipment, connect a hub with input, storage, network and serial functions. Compare OS metadata, including the BSD path and mount state. With two identical adapters, move one to another port and inspect recognition confidence.
- [ ] **Safely eject mounted volumes before moving cables.** Record A, disconnect, wait, reconnect using one different cable or port. Check path labeling and missing functions. If a drive is busy, cancel the operation and close files. Verify that an ambiguous volume has no eject action. Never force unmount.
- [ ] Save a live baseline. Relaunch, sleep and wake the Mac, then inspect the gap and confirm saved snapshots remain unchanged. Toggle Travel mode, notification permission and mute. Confirm launch at login in System Settings and reverse the test changes.
- [ ] To sample a temporary live session, run `.build/PortPilot.app/Contents/MacOS/PortPilot --idle-check` in the background. Measure that PID with `ps -p PID -o etime,time,%cpu,rss` after the window closes at three seconds. The check quits at 28 seconds. Compare multiple samples on the same system.

## Verification scope for 1.2

Development used Apple Silicon, macOS 26.5, the macOS 13.3 SDK and Swift 5.8.1. Live testing was read-only. Registry agreement, observer cycling and window-closed sampling used the actual Mac. The changed dock, serial pair, busy and ambiguous eject responses, denied startup and sleep gaps used controlled inputs. No physical disconnect, eject, host sleep, login transition or external notification delivery was performed. Older OS releases, every peripheral class and a separate clean machine remain manual checks.


The network verification used local interface state and aggregate kernel counters. The topology interaction checks used native views with synthetic records for selection, port traversal, folding, text search and the jump to hardware details. Controller requests used an injected fixture transport. LLDP, Bonjour lifecycle, denial handling, VPN and mixed uplinks used controlled data. Physical switch and dock moves, external controller authentication, controller Keychain writes, actual sleep, physical trackpad gestures and a full VoiceOver session remain hands-on checks. The local installer test used a temporary personal Applications folder.
