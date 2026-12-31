# Building and packaging PortPilot

## Local build

Use a native arm64 terminal on Apple Silicon. The deployment target is macOS 13.0.

Run `./scripts/setup` from the repository root. It checks the host, compiler and SDK, builds the app, verifies its ad hoc signature, then opens it. Install missing tools with `xcode-select --install`. A full Xcode installation is optional. To choose an installed copy for just this command, use `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer ./scripts/setup`.

The project uses Apple frameworks and ships no package dependencies. There is no package resolution or download step. The scripts invoke `swiftc` directly in Swift 5 language mode. The compiler cache, temporary compiler files, rendered icon and app bundles stay under `.build/`. The icon renderer in [Icon.swift](../scripts/Icon.swift) draws each size before `iconutil` assembles the icon.

| Command | Result |
| --- | --- |
| `./scripts/build` | Build and verify `.build/PortPilot.app` without opening it. |
| `./scripts/setup` | Build and open the app. Quit a running copy before testing updates. |
| `./scripts/setup --install` | Build the optimized app, verify it, copy it into `~/Applications` and open it without requesting login startup. The Finder entry point `Install.command` runs the same command. Existing copies stay in place. |
| `./scripts/setup --install --login` | Install for the first time and ask macOS to launch PortPilot at sign-in. [Check the login setting](#start-at-login). |
| `./scripts/setup --upgrade` | Replace an older local installation in `~/Applications` with a verified release build. Quit the installed copy first. |
| `./scripts/upgrade-test` | Verify rollback, signature and version checks using signed fixtures in a temporary home directory. |
| `./scripts/demo --network` | Launch directly into the network lab. |
| `./scripts/demo --thunderbolt` | Open the [Thunderbolt lab](live.md#thunderbolt-ports) with simulated ports, link speeds and a test device. |
| `./scripts/demo` | Build and open a separate instance with simulated devices. |
| `./scripts/test` | Compile and run the test executable with synthetic data. |
| `./scripts/test --live-check` | Compare OS and app inventory, sample local counters, and test observer lifetimes and controlled pause/resume. |
| `./scripts/media` | Run the demo capture in a logged-in desktop session. Review changes to `docs/media` before committing. |
| `./scripts/media --check` | Validate the tracked PNGs, GIFs and icon without launching the app. |
| `./scripts/build release` | Optimize and verify `.build/release/PortPilot.app`. |
| `./scripts/package` | Rebuild the release, archive it, extract a copy, verify the signature, run its smoke check and write a SHA-256 checksum. |

Use `(cd dist && shasum -a 256 -c PortPilot-1.5.0-macOS-arm64.zip.sha256)` to check the local ZIP. The version comes from [Info.plist](../Resources/Info.plist). Before a version bump, update both the marketing version and the integer build number.

## Start at login

Quit any running copy. From the repository root, run this once for a **new** installation.

```sh
./scripts/setup --install --login
```

Already installed? Open `~/Applications/PortPilot.app` and choose **PortPilot → Settings** (⌘,). Under **Startup and monitoring**, turn on **Open PortPilot at login**. Only installed copies at `~/Applications/PortPilot.app` or `/Applications/PortPilot.app` can request login startup. Development builds in `.build/` are replaced on rebuild. Sample settings are read-only.

PortPilot uses Apple’s [main app login item](https://developer.apple.com/documentation/servicemanagement/smappservice/mainapp). If you see **Approval required**, click **Login Items…** and allow PortPilot in System Settings. Return to PortPilot to check that the switch is on. A [pending request](https://developer.apple.com/documentation/servicemanagement/smappservice/status-swift.enum/requiresapproval) needs your approval before macOS will start the app. When macOS identifies a login launch, look for PortPilot in the menu bar. Sign out and back in when convenient to verify startup.

For a read-only registration check from Terminal, run the installed executable.

```sh
~/Applications/PortPilot.app/Contents/MacOS/PortPilot --login-status
```

A successful install can still require login approval. If you are testing the installer, `PORTPILOT_VERIFY_LAUNCH=1` skips login registration even with `--login`. It still creates the installed copy when used with `--install`.

**Refresh this Mac** sets the interval for checking local hardware and network settings. Choose 15 seconds, 30 seconds (default), 1 minute or 5 minutes. PortPilot also responds to changes and wake. Closing the window keeps the monitor running in the menu bar. Thunderbolt port reports and controller reads require your action.

To stop the current session, choose **Quit PortPilot**. To prevent startup at the next sign-in, turn **Open PortPilot at login** off or select **Remove login request** if approval is pending. Do this before moving the app to the Trash. See [privacy and removal](../README.md#privacy-and-removal) for local data and saved credentials.

## Upgrade a local installation

If you only run from the checkout, quit PortPilot, update your trusted source and rerun `./scripts/setup`. For a copy installed by `./scripts/setup --install` or `Install.command`, quit that copy, update the source and run the explicit upgrade command.

```sh
./scripts/setup --upgrade
```

The [upgrade tool](../scripts/upgrade.swift) only targets your own `~/Applications/PortPilot.app`. It verifies the existing and staged apps using macOS Security, checks the signed identifier, executable and ad hoc signature flags, requires a higher build number and refuses a lower marketing version. It refuses linked destinations and a running installed copy. A Developer ID installation must be updated by its original publisher. An ad hoc signature checks integrity and gives no assurance about the author's identity. Review the source before building.

After a smoke test the tool exchanges the two bundles atomically in the same folder. A filesystem without atomic exchange support leaves the old copy untouched. If the installed signature, smoke check or launch request fails, the tool swaps the original bundle back. For an additional window check, run `PORTPILOT_VERIFY_LAUNCH=1 ./scripts/setup --upgrade` in a desktop session. That check opens a temporary session and quits. The normal upgrade asks macOS to launch the new app and leaves it open. Later application errors cannot trigger automatic rollback.

The installer leaves Application Support, preferences and Keychain items alone. The app reads local history on launch. Back up local history before switching versions. A power interruption after exchange can leave the previous bundle inside a hidden `.PortPilot-upgrade-…` folder in `~/Applications`. Quit the app, inspect both versions and signatures before moving anything, and preserve the history files. Never open the older version against newer data without a backup.

## GitHub Actions

[macOS CI](../.github/workflows/ci.yml) defines the pull request and branch filters for build and test runs. A push to a review branch may have no run. For a downloadable artifact, open **Actions → Package PortPilot → Run workflow** and select a trusted revision. Download **PortPilot-macOS-arm64** from the completed run and unpack the outer archive to obtain the ZIP and checksum. The [packaging job](../.github/workflows/package.yml) has read-only repository access. It does not publish a GitHub release. Both jobs use [GitHub's macOS arm64 runners](https://docs.github.com/en/actions/reference/runners/github-hosted-runners) and pin [checkout](https://github.com/actions/checkout/releases/tag/v7.0.1) and [upload-artifact](https://github.com/actions/upload-artifact/releases/tag/v7.0.2) by commit.

## Signing for distribution

Local and workflow builds use `codesign --sign -` for an **ad hoc** signature. They carry no Developer ID or notarization ticket. macOS can refuse to open a downloaded ad hoc app. Build from trusted source locally with `./scripts/setup` and leave Gatekeeper enabled. A new ad hoc binary can trigger a Keychain permission prompt on upgrade.

### Optional Developer ID distribution

Only an authorized release operator should run this command. It sends the staged, signed app to Apple. No credentials are needed for ordinary setup, local packaging or CI.

1. With current Xcode installed, confirm the Developer ID Application identity using `security find-identity -v -p codesigning`. Set `SIGNING_IDENTITY` to its exact name or certificate hash in your shell.
2. Use an existing Keychain profile or store one interactively with `xcrun notarytool store-credentials PortPilotNotary`. Keep credentials outside Git and command history.
3. Run the tests, then explicitly request notarization.

```sh
./scripts/test
SIGNING_IDENTITY="${SIGNING_IDENTITY:?set a Developer ID identity}" NOTARY_PROFILE=PortPilotNotary ./scripts/package --notarize
```

The [package script](../scripts/package) signs a separate copy with the hardened runtime and secure timestamp. It checks the Developer ID Application certificate chain and bundle identifier before submission. An accepted submission is required before stapling the app and building the final `-notarized.zip`. The script extracts that ZIP, verifies the signature, validates the ticket, asks Gatekeeper to assess the extracted app, checks the demo and generates a checksum. Review the submission log with `xcrun notarytool log SUBMISSION_ID --keychain-profile PortPilotNotary` and test the downloaded archive on a separate Mac before distribution.

See Apple's [notarization prerequisites](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution), [command-line notarization workflow](https://developer.apple.com/documentation/security/customizing-the-notarization-workflow) and [certificate requirements](https://developer.apple.com/documentation/technotes/tn3127-inside-code-signing-requirements).
