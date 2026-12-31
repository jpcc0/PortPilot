# PortPilot implementation checklist

## Local integration candidate

These checks cover a synthetic session on Apple silicon. Earlier release checklists below describe previous runs.

- [x] Compare Home Lab’s slowdown, switch move and recovery. Verify Office, Wi-Fi only, no route, missed checks and expired reports separately. Keep the default route distinct from the interface under inspection.
- [x] Trace Web service through Worker 2 and the confirmed Pi 2 association to the independent port 02 report. Stop on gaps, conflicts and stale evidence.
- [x] Exercise mixed Thunderbolt limits, ties, failed matches and explicit label confirmation in the sample.
- [x] Check Go to…, keyboard focus and return, the main window, Settings and the menu bar popover. Verify Solid, color changes, restored defaults and the older SDK fallback with replay and selection intact.
- [x] Check the three install commands, both guide demos, ten Help tasks and synthetic media, including Settings, Thunderbolt and the trace. Test login opt-in and upgrades with isolated installer fixtures.
- [ ] On a capable SDK and macOS 26 or later, inspect native Liquid Glass. Verify system accessibility changes, VoiceOver and the macOS 13 runtime separately.
- [ ] Complete authorized [live and equipment checks](docs/verification.md#live-and-equipment-dependent-follow-ups), including real login, sleep and wake, source consent and physical socket mapping.

## Earlier inventory release

- [x] Build the local inventory, monitor and isolated demo on a shared model.
- [x] Exercise identity, approval history, findings, comparisons and exports.
- [x] Integrate the native window, menu, settings and privacy controls.
- [x] Check live metadata, simulated reconnects, idle cost and both appearances.
- [x] Capture demo media, document usage and verify clean builds and packaging.
- [x] Review the tracked source, workflows and synthetic media.

Use the [release verification checklist](docs/verification.md) for repeatable tests and the remaining physical checks. For publication, compare the local commit with the authorized remote after the push and check the macOS CI run.

## Network release

- [x] Continue the network checkpoint and keep the original USB reducer and v1 handoff.
- [x] Observe local settings and traffic counters. Validate matching, topology and lifecycle behavior.
- [x] Integrate optional read-only inventory providers, port inspection and SVG export.
- [x] Connect Security, Environments, Timeline and incident exports to the same sample and live observations.
- [x] Exercise the synthetic lab, native interaction paths, installer and release ZIP.

## PortPilot 1.3.0

- [x] Reproduce the reference selection, comparison and recovery bugs against 1.2 before changing behavior.
- [x] Keep environments, sessions, source scopes and dated reports separate. Exercise migration, late reads, failed writes, deletion and recovery.
- [x] Follow a sample connection between port 07 and 14. Verify Office on the same adapter has no switch report.
- [x] Trace a sample workload through its confirmed device link and check per-environment readiness.
- [x] Test the nine provider adapters using controlled responses and keep sample data away from live readers.
- [x] Verify the original handoff, redacted incident reports and opt-in replay.
- [x] Exercise local installation safeguards with a disposable home directory.

Use [the verification checklist](docs/verification.md) for current build commands, physical test cases and manual accessibility checks. Publishing a release requires a separate distribution decision.

## PortPilot 1.4.0

- [x] Keep both local sources current with the window closed, on wake and on return.
- [x] Show last successful checks and unavailable sources without changing approvals.
- [x] Verify login registration, the installed app, local traffic counters and idle behavior.
- [x] Capture and check the entire sample gallery, guide and package before publishing.

## PortPilot 1.5.0

- [x] Compare idle Thunderbolt limits separately from connected link speeds and flag ties or missing data.
- [x] Match a newly connected device to a Mac socket and save its user-confirmed label locally.
- [x] Add a simulated Mac, hardware guide, reader and parser tests, keyboard shortcut and interactive website example.
- [ ] Complete [physical port checks](docs/verification.md#thunderbolt-ports) on supported Macs.
