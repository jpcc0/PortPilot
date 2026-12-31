# Reporting a vulnerability

Use [GitHub private vulnerability reporting](https://github.com/jpcc0/PortPilot/security/advisories/new) if the repository offers it. If that form is unavailable, open a minimal issue requesting a private contact method. Withhold reproduction details until a private channel is available.

Include the affected commit, macOS and SDK versions, impact, and minimal steps using synthetic descriptors. Never attach real inventory, private reports, credentials, unredacted serials, signing material or the history file. Report suspected leaks from exports, mistaken approval inheritance and unexpected eject behavior privately.

PortPilot observes OS metadata. Local approval cannot authenticate an accessory or enforce an access policy. Treat all supplied names, classes and serials as untrusted. Disconnect suspect equipment when safe to do so and follow your organization's incident process.

Controller access is optional. Use a least-privilege read-only token or account for a service you are authorized to access. A provider credential is saved with its HTTPS destination in Keychain. Requests run only on an explicit read. Do not upload response bodies, certificate material, full client identifiers, names, addresses or exports when reporting a problem. If a credential was exposed, revoke it with the provider and remove the corresponding local Keychain profile.

The local journals can include IP and DNS configuration, service names, infrastructure, annotations and attachment history. Treat them as private. Controller reports, LLDP and Bonjour data can be incomplete or stale. A missing advertisement or a familiar identifier cannot establish security. See [provider boundaries](docs/providers.md) and [report redaction](docs/reports.md).

The Thunderbolt workspace reads the Mac model and runs `/usr/sbin/system_profiler` with fixed arguments for a local snapshot. Raw output can contain hardware identifiers. PortPilot keeps the snapshot in memory and saves only the location labels you choose with their host port keys. Never post raw System Information output. See [Thunderbolt ports](docs/live.md#thunderbolt-ports).

## Optional sources and local review

Use a separate profile for each site and inventory scope. The Home Assistant adapter exchanges registry messages over a secure WebSocket. A Home Assistant token inherits the user's powers and may authorize control even though PortPilot only requests registry lists. Prefer the [sanitized file option](docs/providers.md#home-assistant) when those permissions are too broad. Kubernetes access requires listing cluster nodes and listing pods in one namespace. See the [provider guide](docs/providers.md#kubernetes-and-k3s) for the two separate bindings. The API permission to list pods can expose more data than the summary fields PortPilot requests.

Different sources can disagree. A confirmed local association, user label, acknowledged finding or reported port cannot establish device authenticity. Never include controller URLs, real identifiers, recovery copies or screenshots of private incidents in a public issue. **Delete history** clears both copies of the incident journal. Remove each saved provider separately and revoke unused credentials at the provider. Replay is opt-in, uses aggregate counters only and stays in memory.

The default local ZIP is ad hoc signed. Verify the checksum against a trusted copy. Use the [upgrade and distribution guide](docs/build.md) for signature checks and recovery. Keep Gatekeeper and certificate validation enabled.

## Background operation

Opening at login requires an explicit choice from the installed app or the installer’s `--login` option. PortPilot uses the macOS main-app login item. It installs no helper or launch daemon. Closing the window keeps local metadata checks running. Quit ends the session. Automatic checks never send network probes, reload a controller using saved credentials or approve a device. See [monitoring and expiry](docs/monitoring.md) for what remains visible when a check fails.

A per-user file lock prevents two current live processes from writing the same history. The lock carries no device data. Simulated readings and test launches never register a login item.
