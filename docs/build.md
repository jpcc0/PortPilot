# Building and packaging PortPilot

## Local build

Use a native arm64 terminal on Apple Silicon. The deployment target is macOS 13.0. The local verification machine ran macOS 26.5 with Apple Swift 5.8.1 and the macOS 13.3 SDK from Command Line Tools. macOS 13 itself has not been exercised here.

Run `./scripts/setup` from the repository root. It checks the host, compiler and SDK, builds the app, verifies its ad hoc signature, then opens it. Install missing tools with `xcode-select --install`. A full Xcode installation is optional. To choose an installed copy for just this command, use `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer ./scripts/setup`.

The project uses Apple frameworks and ships no package dependencies. There is no package resolution or download step. The scripts invoke `swiftc` directly in Swift 5 language mode. The compiler cache, temporary compiler files, rendered icon and app bundles stay under `.build/`. The icon renderer in [Icon.swift](../scripts/Icon.swift) draws each size before `iconutil` assembles the icon.

| Command | Result |
| --- | --- |
| `./scripts/build` | Build and verify `.build/PortPilot.app` without opening it. |
| `./scripts/setup` | Build and open the app. Quit a running copy before testing updates. |
| `./scripts/setup --install` | Copy the verified app into `~/Applications` and open it. The Finder entry point `Install.command` runs the same command. Existing copies are left untouched. |
| `./scripts/demo --network` | Launch directly into the interactive lab. |
| `./scripts/demo` | Build and open a separate instance with simulated devices. |
| `./scripts/test` | Compile and run the test executable with synthetic data. |
| `./scripts/test --live-check` | Compare OS and app inventory, sample local counters, and test observer lifetimes and controlled pause/resume. |
| `./scripts/media` | Run the demo capture in a logged-in desktop session. Review changes to `docs/media` before committing. |
| `./scripts/build release` | Optimize and verify `.build/release/PortPilot.app`. |
| `./scripts/package` | Rebuild the release, archive it, extract a copy, verify the signature, run its smoke check and write a SHA-256 checksum. |

Use `(cd dist && shasum -a 256 -c PortPilot-1.2.0-macOS-arm64.zip.sha256)` to check the local ZIP. The version comes from [Info.plist](../Resources/Info.plist). Before a version bump, update both the marketing version and the integer build number.

## GitHub Actions

[macOS CI](../.github/workflows/ci.yml) builds and tests pull requests and pushes to main or codex/network-topology. For a downloadable artifact, open **Actions → Package PortPilot → Run workflow** and select a trusted revision. Download **PortPilot-macOS-arm64** from the completed run and unpack the outer archive to obtain the ZIP and checksum. The [packaging job](../.github/workflows/package.yml) has read-only repository access. It does not publish a GitHub release. Both jobs use [GitHub's macOS arm64 runners](https://docs.github.com/en/actions/reference/runners/github-hosted-runners) and pin [checkout](https://github.com/actions/checkout/releases/tag/v7.0.1) and [upload-artifact](https://github.com/actions/upload-artifact/releases/tag/v7.0.2) by commit.

## Signing for distribution

Local and workflow builds use `codesign --sign -` for an **ad hoc** signature. They carry no Developer ID or notarization ticket. macOS can refuse to open a downloaded ad hoc app. Build from trusted source locally with `./scripts/setup` and leave Gatekeeper enabled. A new ad hoc binary can trigger a Keychain permission prompt on upgrade.

For a public binary, follow [Apple's notarization workflow](https://developer.apple.com/documentation/security/customizing-the-notarization-workflow) with an authorized Developer ID Application identity and access to Apple's notary service. Use a machine with `xcrun notarytool` and `xcrun stapler`. Keep signing keys and credentials out of the repository and its workflow artifacts.

1. Run `security find-identity -v -p codesigning`. Set `SIGNING_IDENTITY` to the exact Developer ID Application identity or its hash in the current shell. Store notary credentials interactively with `xcrun notarytool store-credentials PortPilotNotary` if that Keychain profile does not already exist.
2. Run the following commands from the repository root in a single shell. This signs a separate copy with the hardened runtime and a [secure timestamp](https://developer.apple.com/documentation/technotes/tn3161-inside-code-signing-certificates).

```bash
./scripts/test && ./scripts/build release
mkdir -p dist
staging=$(mktemp -d .build/sign.XXXXXXXX)
app="$staging/PortPilot.app"
ditto .build/release/PortPilot.app "$app"
codesign --force --options runtime --timestamp --sign "${SIGNING_IDENTITY:?set a Developer ID identity}" "$app"
codesign --verify --strict --verbose=2 "$app"
ditto -c -k --keepParent "$app" "$staging/submission.zip"
xcrun notarytool submit "$staging/submission.zip" --keychain-profile PortPilotNotary --wait
```

3. Proceed only after **Accepted**. For a rejection, use `xcrun notarytool log SUBMISSION_ID --keychain-profile PortPilotNotary` to investigate. Staple the ticket to the app and create a fresh distribution ZIP.

```bash
xcrun stapler staple "$app"
xcrun stapler validate "$app"
codesign --verify --strict --verbose=2 "$app"
spctl --assess --type execute --verbose=2 "$app"
version=$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")
archive="PortPilot-$version-macOS-arm64-notarized.zip"
ditto -c -k --keepParent "$app" "dist/$archive"
(cd dist && shasum -a 256 "$archive" > "$archive.sha256")
```

4. Download and test the final ZIP on a separate Mac before distributing it. The notarization steps require a release identity and are outside the local build and CI paths.
