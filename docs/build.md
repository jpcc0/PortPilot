# Building and packaging PortPilot

## First install

Use Terminal running natively on an Apple silicon Mac with macOS 13 or later. **Only if Apple's Command Line Tools are missing**, run `xcode-select --install` and wait for Apple's installer to finish. Your Mac or organization may require administrator approval for the tools.

Already have the source folder or app? See [existing copies and upgrades](../README.md#existing-copies-and-upgrades). For a new installation, paste these lines together in Terminal.

```sh
git clone https://github.com/jpcc0/PortPilot.git &&
cd PortPilot &&
./scripts/setup --install
```

If you already cloned the project, return to that folder and rerun just `./scripts/setup --install` after the tools finish installing. The Finder entry point `Install.command` in a complete checkout does the same thing. Login startup is [optional](#start-at-login).

Setup checks the Mac, tools and destination before building the optimized app. The first build can take several minutes. It verifies a staged copy and installs it at **`~/Applications/PortPilot.app`** only if that path is still free. Open that app from Finder on subsequent launches. If the launch fails or is interrupted after installation, the verified copy stays at the path printed by setup. Sign in to the desktop and open it there.

| If setup stops | Next step |
| --- | --- |
| Existing copy | Quit it and [upgrade an older local build](#upgrade-a-local-installation). To try the checkout without installing, use `./scripts/setup`. |
| Invalid destination | Check free space and that `~/Applications` is a writable directory you own. Inspect files and links at the destination before changing anything. |
| Wrong architecture or OS | Use a native arm64 terminal on macOS 13 or newer. Check whether the terminal is using Rosetta. |
| Old compiler or SDK | Update Command Line Tools or select a compatible Xcode for this command, then retry setup. |

## Local build

The minimum toolchain is Apple Swift 5.8 with a macOS 13 SDK. A full Xcode installation is optional. To choose an installed copy for one command, use `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer ./scripts/setup`.

The native **Liquid Glass** path requires both a compatible SwiftUI SDK at build time and a compatible macOS runtime. The build script probes SwiftUI support. Earlier SDKs and macOS versions before 26 use standard material. Use `PORTPILOT_DISABLE_GLASS=1 ./scripts/test` to exercise the fallback explicitly. Keep the deployment target at macOS 13.0 when selecting a newer SDK.

The project uses Apple frameworks and ships no package dependencies. There is no package resolution or download step. The scripts invoke `swiftc` directly in Swift 5 language mode. The compiler cache, temporary compiler files, rendered icon and app bundles stay under `.build/`. The icon renderer in [Icon.swift](../scripts/Icon.swift) draws each size before `iconutil` assembles the icon.

| Command | Result |
| --- | --- |
| `./scripts/build` | Build and verify `.build/PortPilot.app` without opening it. |
| `./scripts/setup` | Build and open the app. Quit a running copy before testing updates. |
| `./scripts/setup --install` | Build the optimized app, verify it, copy it into `~/Applications` and open it without requesting login startup. The Finder entry point `Install.command` runs the same command. Existing copies stay in place. |
| `./scripts/setup --install --login` | Install for the first time and ask macOS to launch PortPilot at sign-in. [Check the login setting](#start-at-login). |
| `./scripts/setup --upgrade` | Replace an older local installation in `~/Applications` with a verified release build. Quit the installed copy first. |
| `./scripts/install-test` | Rehearse setup in a temporary checkout and home with a signed fixture and a stand-in for `open`. Exercises preflight, collisions, login opt-out and launch failures without opening a window. |
| `./scripts/upgrade-test` | Verify rollback, signature and version checks using signed fixtures in a temporary home directory. |
| `./scripts/demo --network` | Launch directly into the network lab. |
| `./scripts/demo --thunderbolt` | Open the [Thunderbolt lab](live.md#thunderbolt-ports) with simulated ports, link speeds and a test device. |
| `./scripts/demo` | Build and open a separate instance with simulated devices. |
| `./scripts/test` | Compile and run the test executable with synthetic data. |
| `./scripts/test --live-check` | Compare OS and app inventory, sample local counters, and test observer lifetimes and controlled pause/resume. |
| `./scripts/media` | Run the demo capture in a logged-in desktop session. Review changes to `docs/media` before committing. |
| `./scripts/media --check` | Validate the tracked PNGs, GIFs and icon without launching the app. |
| `./scripts/build release` | Optimize and verify `.build/release/PortPilot.app`. |
| `./scripts/package` | Build and [check a local testing ZIP](#local-package-check) and SHA-256 checksum in `dist/`. |

## Start at login

Quit any running copy. From the repository root, run this once for a **new** installation.

```sh
./scripts/setup --install --login
```

Already installed? Open `~/Applications/PortPilot.app` and choose **PortPilot → Settings** (⌘,). Under **Startup and monitoring**, turn on **Open PortPilot at login**. Only installed copies at `~/Applications/PortPilot.app` or `/Applications/PortPilot.app` can request login startup. Development builds in `.build/` are replaced on rebuild. Login and monitoring settings are read-only in the sample. Appearance changes there stay in memory.

PortPilot uses Apple’s [main app login item](https://developer.apple.com/documentation/servicemanagement/smappservice/mainapp). If you see **Approval required**, click **Login Items…** and allow PortPilot in System Settings. Return to PortPilot to check that the switch is on. A [pending request](https://developer.apple.com/documentation/servicemanagement/smappservice/status-swift.enum/requiresapproval) needs your approval before macOS will start the app. When macOS identifies a login launch, look for PortPilot in the menu bar. Sign out and back in when convenient to verify startup.

For a read-only registration check from Terminal, run the installed executable.

```sh
~/Applications/PortPilot.app/Contents/MacOS/PortPilot --login-status
```

A successful install can still require login approval. In a disposable desktop account, `PORTPILOT_VERIFY_LAUNCH=1` checks a temporary live window and quits. It skips login registration even with `--login`. It still creates the installed copy when used with `--install`. For an isolated rehearsal with synthetic data use `./scripts/install-test`.

**Refresh this Mac** sets the interval for checking local hardware and network settings. Choose 15 seconds, 30 seconds (default), 1 minute or 5 minutes. PortPilot also responds to changes and wake. Closing the window keeps the monitor running in the menu bar. Thunderbolt port reports and controller reads require your action.

To stop the current session, choose **Quit PortPilot**. To prevent startup at the next sign-in, turn **Open PortPilot at login** off or select **Remove login request** if approval is pending. Do this before moving the app to the Trash. See [privacy and removal](../README.md#privacy-and-removal) for local data and saved credentials.

## Upgrade a local installation

Quit PortPilot and back up local history. From the existing checkout, inspect the current branch and your changes.

```sh
git status --short --branch
git diff
git diff --cached
```

If you have edits or untracked files, stop and save them in a separate backup or local commit first. On a clean branch tracking the intended upstream, review incoming commits before fast-forwarding. If the branches have diverged, stop and resolve that separately. Keep your changes intact.

```sh
git fetch
git log --oneline HEAD..'@{upstream}'
git diff HEAD..'@{upstream}'
git merge --ff-only '@{upstream}'
```

If you only run from the checkout, rerun `./scripts/setup`. For a local app installed by setup or `Install.command`, run the upgrade explicitly.

```sh
./scripts/setup --upgrade
```

An upgrade refusal returns a nonzero status and leaves the installed app in place. **Already installed** means the version and build match. **Cannot upgrade** means the build did not increase or the marketing version went backwards. A higher build of the same marketing version is eligible. To try source edits at the same build, use `./scripts/setup`. A different signing policy requires an update from the original publisher. Only use `--install` when the destination is empty.

The [installer](../scripts/upgrade.swift) only targets your own `~/Applications/PortPilot.app`. It checks the current copy and the checkout's version before the full build. It then checks the signed identifier, executable, ad hoc signature flags and version ordering again using the actual bundles. Links and a running installed copy block the upgrade. An ad hoc signature checks integrity and gives no assurance about the author's identity. Review the source before building.

After a smoke test the tool exchanges the two bundles atomically on the same volume. A filesystem without atomic exchange support leaves the old copy untouched. If the installed smoke check or launch request fails and both bundles still verify, the tool swaps the original back. If either copy changes or can’t be verified after exchange, the tool stops and reports both paths for inspection.

For an additional window check, run `PORTPILOT_VERIFY_LAUNCH=1 ./scripts/setup --upgrade` in a desktop session. That check opens a temporary session and quits. The normal upgrade asks macOS to launch the new app and leaves it open. Later application errors cannot trigger automatic rollback.

The installer leaves Application Support, preferences and Keychain items alone. The app reads local history on launch. **Restored** gives the previous version and location after a failed upgrade. If restoration fails or power is interrupted after exchange, the previous bundle may be inside a hidden `.PortPilot-upgrade-…` folder in `~/Applications`. Quit the app, inspect both versions and signatures before moving anything, and preserve the history files. Never open the older version against newer data without a backup.

## Local package check

Use a trusted checkout. For a new version, review both `CFBundleShortVersionString` and the increasing integer `CFBundleVersion` in [Resources/Info.plist](../Resources/Info.plist). The ZIP name uses the marketing version. Run the local package command and repeat the checks on the resulting files without rebuilding.

```sh
./scripts/package
version=$(plutil -extract CFBundleShortVersionString raw Resources/Info.plist)
zip="PortPilot-$version-macOS-arm64.zip"
(cd dist && shasum -a 256 -c "$zip.sha256")
./scripts/check-release "dist/$zip"
```

The [checker](../scripts/check-release) expects a ZIP and its adjacent `.zip.sha256` file. It compares the exact filename and digest before extracting a fresh copy. It compares the bundle version and build with the checkout, checks `com.jpcc0.PortPilot`, the executable, icon and application type, and requires arm64 and macOS 13.0 in the appropriate bundle and Mach-O fields. It verifies the signature and runs the extracted executable's synthetic `--smoke` check. A zero exit and the smoke success message are both required.

**Local and workflow ZIPs are ad hoc testing artifacts.** A matching checksum alone cannot establish who built the app. Only check trusted files because the last step runs code. macOS may refuse a downloaded ad hoc app. Leave Gatekeeper enabled and use the source install above. A new ad hoc binary can trigger a Keychain permission prompt on upgrade.

## GitHub Actions

[macOS CI](../.github/workflows/ci.yml) defines the pull request and branch filters for build and test runs. The macOS 15 job checks the guides, tests, installers, media and optimized app. A macOS 26 job verifies that the native glass path is selected, exercises the Settings window and repeats the suite with glass disabled. A push to a review branch may have no run. For internal testing, open **Actions → Package PortPilot → Run workflow** and select a trusted revision. The [read-only packaging job](../.github/workflows/package.yml) runs the fixture tests and verifies that the ad hoc ZIP fails the distribution check. It has no publishing step.

Download **PortPilot-macOS-arm64-ad-hoc** from the completed run and unpack the outer artifact to obtain the ZIP and checksum. Use the same trusted revision for the local checks. This workflow provides no public download. Both jobs use [GitHub's macOS arm64 runners](https://docs.github.com/en/actions/reference/runners/github-hosted-runners) and pin [checkout](https://github.com/actions/checkout/releases/tag/v7.0.1) and [upload-artifact](https://github.com/actions/upload-artifact/releases/tag/v7.0.2) by commit.

## Signing for distribution

### Private maintainer steps

Only the authorized release owner should perform these steps. **`--notarize` sends the signed app to Apple.** Ordinary setup, local packaging and workflow checks need no signing credentials.

1. Review the clean release commit, version and build. Run `./scripts/test`, `./scripts/install-test`, `./scripts/upgrade-test`, the local package check and the [release checklist](verification.md). Record the results privately.
2. On the authorized signing Mac with current Xcode, select the Developer ID Application identity. Export `SIGNING_IDENTITY` as its exact name or certificate hash. Export the ten-character `EXPECTED_TEAM_ID` from the owner's trusted signing records, independently of the app being tested.
3. Export `NOTARY_PROFILE` as the name of the owner's configured notarytool Keychain profile. Keep secrets out of Git, logs and command history. When approved for submission, run the following from the reviewed checkout.

```sh
./scripts/package --notarize
version=$(plutil -extract CFBundleShortVersionString raw Resources/Info.plist)
zip="PortPilot-$version-macOS-arm64-notarized.zip"
./scripts/check-release --distribution "dist/$zip"
```

The [package script](../scripts/package) signs a separate copy with the hardened runtime and secure timestamp. It checks the Developer ID Application certificate chain, team and identifier before submission. Apple must accept the submission before the script staples the ticket and creates the final ZIP. Review the submission log privately with `xcrun notarytool log SUBMISSION_ID --keychain-profile "$NOTARY_PROFILE"`. Stop on any failure.

Distribution mode repeats the archive checks on the **final extracted app**. It requires the expected Developer ID Application team and chain, hardened runtime, timestamp, a valid stapled ticket and a successful Gatekeeper execution assessment before smoke testing. Record the final SHA-256, commit, build, expected team and submission ID separately. Preserve the ZIP byte for byte.

### Verify a fresh download

Before publication, stage the final ZIP and checksum privately. On a separate supported Apple silicon Mac, download both through the intended delivery path with quarantine intact. Keep the ZIP in a fresh folder and compare its SHA-256 with the separately recorded digest. From the matching reviewed checkout, set the owner-provided `EXPECTED_TEAM_ID` and use the actual download folder.

```sh
version=$(plutil -extract CFBundleShortVersionString raw Resources/Info.plist)
download="$HOME/Downloads/PortPilot-$version-macOS-arm64-notarized.zip"
shasum -a 256 "$download"
./scripts/check-release --distribution "$download"
```

Stop if the digest or any check differs. In a disposable desktop account, unpack the same download with Finder and confirm normal first launch with Gatekeeper enabled. Check startup consent and quit. Publication is a separate owner decision. Repeat the download checks on the delivered files after any approved publication.

See Apple's [notarization prerequisites](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution), [command-line notarization workflow](https://developer.apple.com/documentation/security/customizing-the-notarization-workflow) and [certificate requirements](https://developer.apple.com/documentation/technotes/tn3127-inside-code-signing-requirements).
