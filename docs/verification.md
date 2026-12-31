# Release verification for 1.5

Use this as a checklist on a logged-in Apple Silicon Mac. An unchecked item needs verification. Record the commit, OS, SDK and Swift version, display size, appearance and observed result privately under an ignored directory. Keep real addresses, names, reports and credentials out of committed artifacts.

## Thunderbolt ports

- [ ] Run `./scripts/demo --thunderbolt`. Check a 20 Gb/s display link, one 40 Gb/s idle limit and an unknown limit. Choose **Show a tie** and verify two highlighted ports. Choose **Reset sample**, **Find a port**, then **Check again**. Confirm the simulated SSD appears on Port 2 and the location is editable.
- [ ] Open **Workspace → Thunderbolt** (⌥⌘9) on a live Mac. Compare each bus, receptacle, connection state and rate with System Information → Thunderbolt/USB4. Check a Mac with equal limits, a mixed USB and Thunderbolt layout, and a report with missing speeds. Never assign a faster port based on an unknown value.
- [ ] With a known Thunderbolt cable and accessory, choose **Find a port** and connect to one empty Mac socket. Choose **Check again**, name the detected port and verify persistence after relaunch. Eject mounted disks before changing cables. Repeat for a different socket. Check that a USB-only device or simultaneous port changes cannot generate a false match.
- [ ] Confirm a downstream dock socket does not appear as a Mac port. Sleep, hide and reopen the app during a check. Ensure late results never appear in a new session, and that the normal monitoring timer does not start further profiler processes.
- [ ] Test removal of a label, switching between live and sample modes, and narrow window widths in light and dark mode. Compare the interactive [web example](https://jpcc0.github.io/PortPilot/#thunderbolt) with the simulated Mac.

## Startup and fresh readings

- [ ] From a disposable user account on a Mac, install via `./scripts/setup --install`. Confirm registration requires an explicit choice. Enable it in Settings. Check the state with `~/Applications/PortPilot.app/Contents/MacOS/PortPilot --login-status`. If macOS asks, review the request in Login Items. Check a real sign-out and sign-in only with the account owner’s consent.
- [ ] Close the main window. Wait for two selected intervals. Open the menu and inspect the times under the sidebar status. Verify the window and menu do not create additional observers. Use **Quit** to stop.
- [ ] Select each interval. Ensure clicks, wake and events refresh without changing the selected accessory, approval or saved view. Confirm the live download rate updates while foregrounded and disappears in Saved.
- [ ] In **Try sample lab**, use **Simulate → Miss a network check**. Confirm the previous time stays fixed, the current path disappears and **Retry sample check** reveals the slower link. Review, simulate the fix and check again.
- [ ] With a dated fixture, verify an expired switch report loses its current port and yields an unverified comparison. Local refresh must never advance the report’s timestamp or sign in to a provider.

## Build, launch and package

From the root of a clean checkout, inspect the scripts and run the following commands. The launch checks open a temporary app instance and close it after the window check. Run normal setup and demos separately for interactive testing.

```sh
./scripts/test
./scripts/build release
.build/release/PortPilot.app/Contents/MacOS/PortPilot --smoke
PORTPILOT_VERIFY_LAUNCH=1 ./scripts/setup
PORTPILOT_VERIFY_LAUNCH=1 ./scripts/demo --network
PORTPILOT_VERIFY_LAUNCH=1 ./scripts/demo --thunderbolt
./scripts/test --live-check
./scripts/upgrade-test
./scripts/media
./scripts/media --check
./scripts/package
git diff --check
```

- [ ] Rerun setup. Verify the app opens and no account, package download or elevated permission is required. Check a fresh launch with no controller profile. Run `./scripts/demo` and `./scripts/demo --network` separately.
- [ ] Use [upgrade fixtures](build.md#upgrade-a-local-installation) to exercise refusal of untrusted or older builds, rollback and preservation of existing data. Test an actual upgrade only on a backed-up, disposable installation. Keep a separate backup of local history before testing an older app.
- [ ] Verify the checksum in `dist/`, inspect the ZIP and test the extracted app. Record signature type separately from launch and smoke results. Review [packaging instructions](build.md).
- [ ] Check the branch SHA, workflow trigger and actual run for that commit. Record absent, pending, failed and passed checks separately.

## Deterministic tests

The default test runner uses controlled inputs. These checks do not require a physical port move, login to a real controller, system sleep or volume unmount.

| Test area | Examples to confirm in the suite |
| --- | --- |
| [Connections](../Tests/ConnectionTests.swift) | Same adapter in two environments, explicit reference, LLDP expiry, late callbacks, 16- and 48-port models, missing cluster evidence, recheck and sample access guards |
| [Scoped comparisons](../Tests/ScopeTests.swift) | Independent provider inventories, cross-switch moves, reversed edges, ambiguous or missing assignments, incomplete coverage and local settings |
| [Inventory](../Tests/DirectoryTests.swift) | Scoped identity, history, reversible links, conflicts and readiness |
| [Incident history](../Tests/CaseTests.swift) | DNS change, missing reading and verified recovery, notification scope, redaction, previous-format fixture, ordered saves, failed writes, recovery, deletion and sample transition |
| [Replay](../Tests/ReplayTests.swift) | Counter deltas, reset and sleep gaps, timed retention, cancellation and teardown |
| [Sources](../Tests/ProviderTests.swift) | Synthetic provider responses, API destination restrictions, paging, denial, malformed data, supported metadata and explicit Mac association |
| [Hardware](../Tests/HistoryTests.swift) and [exports](../Tests/Exports.swift) | Matching, spoofable descriptors, approval immutability, notification coalescing, report privacy and Blackbox v1 round trips |

## Interactive sample walkthrough

- [ ] In **Home Lab**, inspect port 14, address `192.0.2.42`, VLAN 20 and 100 Mb/s. Select **Saved** for port 07 and 1 Gb/s. Check the eight active ports and the NAS on port 12. Keep the NAS selected through Saved and Current. Try the list, keyboard traversal and VoiceOver labels.
- [ ] Open **Review changes**. Inspect the two separate observations and their sources. Check again while the issue remains, simulate the fix and recheck. Confirm a verified recovery in Timeline. Switch to **Office**. Local readings should remain usable without a reported switch port.
- [ ] In **Inventory**, follow Web service to Worker 2, the user-linked Pi 2 and port 02. Try the source and history filters, edit a local alias, unlink and relink records. Confirm approvals do not transfer. Mark a device required or optional. Check the four lab conditions and their evidence.
- [ ] In **Topology**, follow Lab switch port 16 to Core switch and port 08 to the router. Check that the SSD and serial adapter stay USB accessories. Fold a branch, search, use ⌘I and ⌘0, then inspect both physical and logical layers. Save a redacted SVG and check its labels and XML. Use only synthetic data when testing the opt-in detailed SVG.
- [ ] In **Activity**, try replay. Scrub across a gap and a rate change. Pause, reduce retention and clear. Confirm no baseline or incident mark changes.
- [ ] In **Security**, inspect a new keyboard interface and changed DNS. Verify **Alerts**, expected maintenance, snooze, acknowledgement, reopen, bookmark and private notes. Compare a filtered export with **Report this incident**. The latter can include nearby unfiltered readings. Inspect JSON and PDF for private strings, dates, confidence and recheck outcomes.
- [ ] In the separate Desk dock sample, save a hardware baseline, simulate changes and inspect keyboard capability and SSD link negotiation independently. Keep under review and confirm the original approval. Check A/B path labels. Disconnect and reconnect the simulated serial adapter. Export that adapter's latest reconnect and compare the file byte-for-byte with [the fixture](../Tests/Fixtures/portpilot.events.ndjson). Check stable IDs and opaque aliases on a repeated multi-device export.

## Media and accessibility

- [ ] Run the [capture script](../scripts/media) on a logged-in desktop. Inspect all 21 PNGs and ten GIFs listed by the [media verifier](../scripts/VerifyMedia.swift). The verifier removes auxiliary PNG metadata, decodes every GIF frame and checks looping, dimensions, size and timing. It does not check visual accuracy or privacy.
- [ ] Inspect the first, middle and last frame of each GIF at its playback size. Check that the flagship demo shows a working link, port move, slowdown, comparison and verified recovery. Look for clipped inspectors, distracting motion, disclosure of real data or unrelated UI. Confirm documentation links and alt text against the staged files and rendered branch.
- [ ] Review private screenshots in `.build/`, including the Office and NAS cases, narrow and wide pages, long aliases, large values, menu bar and Settings. Check the actual minimum window size and a large desktop in both appearances. Test keyboard-only navigation, focus order, VoiceOver, Increase Contrast, Reduce Motion and larger text. Verify that filters and selections survive a refresh.

## Live and equipment-dependent follow-ups

Run only authorized read-only checks. Use simulated cases for unavailable equipment. Never disconnect hardware, change a network or eject a volume merely to satisfy this checklist.

- [ ] With stable connections, compare local hardware metadata to the OS registry and interface fields to System Settings. The live runner checks registry agreement, observer lifetime, local configuration, debouncing, controlled pause and resume, and local counters. Record discrepancies privately.
- [ ] When available during ordinary use, check Wi-Fi, Ethernet, mixed default routes, disconnected state, VPN, two similar adapters and an attached dock. Validate negotiated rates separately from USB and traffic. Compare serial paths without opening ports. Verify refusal, retry and missing-source explanations.
- [ ] Observe an ordinary sleep and wake. Look for a gap, renewed local readings, invalidated optional sources and preserved reference dates. Check login launch and native notification behavior only with permission. Verify the original hardware reference after relaunch.
- [ ] In an authorized lab, compare a known switch assignment, VLAN and firmware to the source. Test opt-in Bonjour and an existing LLDP service. Validate live profile permissions, Keychain save and removal, trusted TLS, cancellation and rate limits. Verify Kubernetes namespace and placement, Home Assistant bridge and entity separation, and overlay peer semantics with the corresponding administrators. Fixture success cannot establish compatibility with a particular controller version.
- [ ] Measure launch, refresh latency, memory and idle CPU before and after under matching conditions. Use the same build configuration, interfaces, display state and replay setting. The app's `--idle-check` mode opens a temporary live session, closes its window after about three seconds and exits after about 28 seconds. Sample only its PID. This short run ends before the first scheduled 30-second check. To include scheduled checks, measure the regular app with its window closed for at least 70 seconds. Keep replay off for the idle comparison and measure its opt-in cost separately.
