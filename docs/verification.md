# Release verification

Use a logged-in Apple Silicon Mac. Keep private output in an ignored directory. Run from the repository root. No step requires another app or a fixed network port.

## Repeatable checks

- [ ] Start from a clean checkout. Run `./scripts/setup` twice, then quit. Run `./scripts/demo`. For short-lived automated launch checks, set `PORTPILOT_VERIFY_LAUNCH=1` for each command. This opens the normal app using in-memory history, checks the window and closes it after three seconds.
- [ ] Run `./scripts/test`. This covers matching, topology, spoofable descriptors, gaps, approval immutability, workflows, port checks, storms, notification deduplication, denied sessions, simulated eject, PDF redaction and Blackbox round trips.
- [ ] Run `./scripts/test --live-check` with stable connections. It compares live IOKit metadata with one in-memory OS registry dump and checks observer counts during refresh bursts, restarts and teardown. It never detaches a device.
- [ ] In the sample, save the baseline and simulate changes. Verify separate findings for keyboard capability, SSD negotiation and the route. Review the saved arrangement and choose **Keep under review**. Approve a new version and compare the older revision in History. Revoke, then forget. Confirm live history is unaffected.
- [ ] Disconnect and reconnect the sample serial adapter. Export its latest reconnect. Compare the chosen file with `cmp Tests/Fixtures/portpilot.events.ndjson /path/to/portpilot.events.ndjson`. Export all devices too. Inspect aliases, timestamps and classes. Review both report previews with and without notes.
- [ ] Run `./scripts/media`. Review the seven PNGs and both looping GIFs, including the network comparison. Check the dark and narrow captures in `.build/`. No other windows, user settings or real inventory belong in the published images.
- [ ] Run `./scripts/package`. Check the extracted signature, smoke test and checksum output. Check archive contents for the app bundle only. Confirm the [Actions jobs](build.md) on the intended commit.

## Network checks

- [ ] Open Network with ⌘3. In sample mode, follow the uplink to the core switch, inspect the router, open Services, save a baseline, simulate changes and verify five changes. Check both appearances and the narrow capture.
- [ ] On your own Mac check the correct Ethernet adapter against System Settings. Switch between Wi-Fi and Ethernet. Confirm that the USB link rate and Ethernet speed remain separate. Check the unavailable states with no LLDP daemon and no imported map.
- [ ] On an authorized network test opt-in Bonjour, denial, stopping the browser and lack of advertisements. Import a compatible export, a map for another address and an expired report. Confirm that missing evidence is not a new finding. Save, reload and delete a network baseline without changing hardware approvals.

## Hands-on checks

- [ ] Try the smallest window and a desktop width in light and dark appearances. Test a very long accessory alias, large capacities and missing fields. Verify reduced motion, keyboard navigation, VoiceOver names and focus order, table selection, inspector collapse and clipboard content.
- [ ] On suitable equipment, connect a hub with input, storage, network and serial functions. Compare OS metadata, including the BSD path and mount state. With two identical adapters, move one to another port and inspect recognition confidence.
- [ ] **Safely eject mounted volumes before moving cables.** Record A, disconnect, wait, reconnect using one different cable or port. Check path labeling and missing functions. If a drive is busy, cancel the operation and close files. Verify that an ambiguous volume has no eject action. Never force unmount.
- [ ] Save a live baseline. Relaunch, sleep and wake the Mac, then inspect the gap and confirm saved snapshots remain unchanged. Toggle Travel mode, notification permission and mute. Confirm launch at login in System Settings and reverse the test changes.
- [ ] To sample a temporary live session, run `.build/PortPilot.app/Contents/MacOS/PortPilot --idle-check` in the background. Measure that PID with `ps -p PID -o etime,time,%cpu,rss` after the window closes at three seconds. The check quits at 28 seconds. Compare multiple samples on the same system.

## Original hardware release verification scope

Development used Apple Silicon, macOS 26.5, the macOS 13.3 SDK and Swift 5.8.1. Live testing was read-only. Registry agreement, observer cycling and window-closed sampling used the actual Mac. The changed dock, serial pair, busy and ambiguous eject responses, denied startup and sleep gaps used controlled inputs. No physical disconnect, eject, host sleep, login transition or external notification delivery was performed. Older OS releases, every peripheral class and a separate clean machine remain manual checks.
