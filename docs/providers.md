# Sources and controller inventory

A Mac can tell you its route and link speed. An unmanaged switch usually has no API to identify the socket. A client list, a matching IP or a VM name alone cannot establish a cable path. Use an existing LLDP report, a switch report you trust or a user label to supply missing context.

## Read a snapshot

1. Open **Sources** or choose **Read controller inventory…** and select an interface and provider. The interface supplies local context. macOS chooses the route to the API, which can be on a different network.
2. Enter a profile name and the direct HTTPS origin, such as `https://controller.example.com:8443`. Omit paths, sign-in details, queries and fragments. Use a certificate trusted by macOS and valid for this host.
3. Use a dedicated identity with the least access available. Check the destination and enter the identifiers and credential. **Save to Keychain** stores all of these together on this Mac. Saving replaces only a profile with this provider and name. Every replacement starts a new comparison scope because the account or its permissions may have changed.
4. To reuse a profile, choose **Find saved profiles**, then **Load profile**. Profiles from 1.2 appear as **Original profile (1.2)**. Review the origin and scope before reading. Saving and loading do not contact the service. Changing the destination requires a new credential.
5. Choose **Read inventory** or **Check setup and read**. Review **Devices**, **Ports** and **Links**. Filter by name, address or port. **Cancel** stops a pending read. The app makes no scheduled requests.
6. For UniFi, choose **Read ports** beside any adopted device. PortPilot reloads the site lists to confirm membership, then requests only that device’s detail. A switch on a later page works the same way as the first. A missing, denied or malformed result cannot replace the earlier preview. A reported parent is a logical relationship.
7. **Open in Topology** shows the map. **Show** focuses a row. Either action uses the current interface and requires a local address. PortPilot keeps this Mac separate unless you independently verify the suggested wired client. Return to the preview to resume without another read. **Close preview** shows profile settings. Changing the link, session or provider discards the preview.

**Opening a map stores local evidence in plain text.** This may include profile and device labels, addresses, firmware, VLANs and ports. Choose non-sensitive profile labels. Source-specific history distinguishes provider, profile, server, tenant or site, selection and credential revision. Even a successful read may reflect only the records visible to that account. Absence alone cannot prove removal.

**Forget** deletes the selected Keychain profile. It leaves old observations and approved versions intact. Revoke expired or unused credentials at the source as well. See [local data and deletion](network.md#what-stays-on-this-mac). Sample mode skips Keychain and network access.

## Supported APIs

| Provider | Profile and read scope | Evidence returned when available |
| --- | --- | --- |
| UniFi | Local UniFi OS console, site UUID and Network integration API key. See [local API setup](https://help.ui.com/hc/en-us/articles/30076656117655-Getting-Started-with-the-Official-UniFi-API). | [Adopted devices](https://developer.ui.com/network/v10.6.109/getadopteddeviceoverviewpage) and [connected clients](https://developer.ui.com/network/v10.6.102/getconnectedclientoverviewpage). [Details](https://developer.ui.com/network/v11.0.97/getadopteddevicedetails) for the selected device supply parent IDs, port state, link speed and PoE. Parent IDs give logical links. Client records alone supply no port. |
| Cisco Meraki | Select the [regional Dashboard origin](https://documentation.meraki.com/Platform_Management/Product_Information/Overviews_and_Datasheets/Cisco_Meraki_Global_Cloud_Infrastructure). Enter the network ID and a read-only [API key](https://developer.cisco.com/meraki/api-v1/authorization/). An optional switch serial must occur in this inventory. | [Network devices](https://developer.cisco.com/meraki/api-v1/get-network-devices/) and [clients](https://developer.cisco.com/meraki/api-v1/get-network-clients/) seen over five minutes. Only online wired clients with a switch serial and port qualify for an assignment. The selected switch adds [configuration](https://developer.cisco.com/meraki/api-v1/get-device-switch-ports/) and [status](https://developer.cisco.com/meraki/api-v1/get-device-switch-ports-statuses/), including LLDP peers, VLAN, uplink, negotiated speed, average traffic in kb/s and delivered PoE energy in Wh over one hour. The latest interval may be incomplete. |
| MikroTik | RouterOS 7 HTTPS origin, dedicated username and password with read and REST API access. [RouterOS REST](https://manual.mikrotik.com/docs/developer-guides/rest-api/) uses HTTP Basic over TLS. | Board, version, Ethernet state, configured PoE mode and [bridge PVID](https://help.mikrotik.com/docs/spaces/ROS/pages/28606465/Bridge%2BVLAN%2BTable). The [LLDP detail menu](https://manual.mikrotik.com/docs/cli-reference/ip/neighbor/lldp/) must exist for neighbor links. PortPilot reads existing advertisements and leaves the router's discovery settings untouched. |
| TP-Link Omada | Omada Interface Access Address, Omada ID and site ID. Select an existing access token or a supported API key. See [Omada Open API](https://support.omadanetworks.com/us/document/139218/) and the version-specific **Online API Document** in the controller. | The v1 [device](https://shamalawy.github.io/omada-mcp/reference/device) and [client](https://shamalawy.github.io/omada-mcp/reference/client) lists expose model, firmware, state and optional uplink or wired client details. PortPilot joins connected devices by reported MAC and active wired clients by switch MAC and port. A parent without a reported switch port stays logical. |
| Aruba Central | **Classic Central** regional HTTPS API gateway and a current read-only [access token](https://developer.arubanetworks.com/central/docs/api-request). The scope covers the visible account. The optional serial adds detail for one online switch. | [Switches](https://developer.arubanetworks.com/central/reference/apiexternal_controllerget_switches) and [connected wired clients](https://developer.arubanetworks.com/central/reference/apiexternal_controllerget_wired_clients), joined only where the API supplies an associated switch serial and interface port. [Port details](https://developer.arubanetworks.com/central/reference/apiexternal_controllerget_switch_ports) may include uplink, speed, VLAN, PoE state and Tx/Rx usage. The API leaves the units of speed and usage unspecified. |
| Proxmox VE | HTTPS origin, commonly on port 8006. Enter the full audit token ID in the form `user@realm!token` and its secret separately. See [API token authentication](https://pve.proxmox.com/wiki/Proxmox_VE_API). | [Cluster resources](https://github.com/proxmox/pve-manager/blob/master/PVE/API2/Cluster.pm) visible to the token. Hosts, QEMU VMs and LXC containers show their reported state. Guest placement is logical and requires a matching visible host. |
| Tailscale | Fixed API origin and a pre-issued [OAuth access token](https://tailscale.com/docs/features/oauth-clients) with `devices:core:read`. The target is the token's tailnet. | [Device list](https://tailscale.com/api) with [default device fields](https://github.com/tailscale/tailscale/blob/main/client/tailscale/devices.go) such as hostname, first address, OS, client version and last seen. Tailnet membership creates no peer links. A last-seen time does not prove current availability. |
| Home Assistant | Direct HTTPS origin for the installation and a dedicated user token, or the sanitized file below. | Registered areas, devices, bridge relationships and a subset of entity metadata. No live states or device control. |
| Kubernetes / K3s | Direct HTTPS API server origin, namespace and existing bearer token. | Cluster node readiness and observed pod state and placement in one namespace. |

## Home Assistant

Use a dedicated non-admin user authorized to read these registries. The [authentication API](https://developers.home-assistant.io/docs/auth_api/) documents long-lived access tokens created in the user profile under Security. **A token inherits user permissions.** A [regular user may control devices](https://www.home-assistant.io/faq/household-use/). The token is not limited to inventory. If that access is too broad, use the file option below. Do not grant administrator rights just to make a read succeed.

PortPilot upgrades to the [secure WebSocket API](https://developers.home-assistant.io/docs/api/websocket/) at `/api/websocket`, authenticates after the server greeting and sends three list commands. The installed Home Assistant Core version must support [area](https://github.com/home-assistant/core/blob/dev/homeassistant/components/config/area_registry.py), [device](https://github.com/home-assistant/core/blob/dev/homeassistant/components/config/device_registry.py) and [entity](https://github.com/home-assistant/core/blob/dev/homeassistant/components/config/entity_registry.py) registries. These commands follow Core’s frontend interfaces and can vary by release. Unsupported commands or denied permissions stop the read. There is no fallback to an export of all states.

Raw registry replies may include sensitive metadata. PortPilot reduces them in memory to display labels, area, model, manufacturer, firmware, opaque keys and logical relationships. A bridge, a light attached to that bridge and a light entity appear separately. Only enabled, visible entities attached to known devices in these domains are retained — `light`, `fan`, `switch`, `climate`, `cover`, `sensor`, `binary_sensor`, `button`, `update`. No state, history, camera image, audio, service call or event subscription is requested.

### Import without a token

In **Home Assistant** choose **Import sanitized Home Assistant JSON…**. Use a UTF-8 file up to 1 MiB in the following shape. Use a different pseudonymous `source` per installation. Reuse stable aliases for the same registry entries and set the real UTC observation time. The example stays historical when opened. File and live observations have distinct scopes.

```json
{
  "version": 1,
  "source": "demo-house",
  "observed": "2026-01-15T12:00:00Z",
  "areas": [{"area_id": "a1", "name": "Desk"}],
  "devices": [
    {"id": "d1", "name": "Bridge"},
    {"id": "d2", "name": "Lamp", "area_id": "a1", "via_device_id": "d1", "sw_version": "v2"}
  ],
  "entities": [
    {"id": "e1", "entity_id": "light.desk", "device_id": "d2", "name": "Desk light"}
  ]
}
```

Include all three arrays even when empty. Device rows may also include `manufacturer` and `model`. Entity rows may include `area_id`. Omit unused fields. Registry values must be nonempty strings of at most 100 characters without control characters. Other keys, raw backups and state exports are rejected. Keep labels free of personal data.

## Kubernetes and K3s

Use the API server’s HTTPS origin, commonly `https://cluster.example.com:6443`. Choose one namespace and supply a short-lived token issued for a dedicated principal. No kubeconfig, shell command or credential plugin is used. The client does not install a CA or skip certificate verification.

Ask the cluster administrator for these two [RBAC rules](https://kubernetes.io/docs/reference/access-authn-authz/rbac/). Bind both to that principal.

| Scope | Binding | Core API resource | Verb |
| --- | --- | --- | --- |
| Cluster | ClusterRole with ClusterRoleBinding | `nodes` | `list` |
| Selected namespace | Role with RoleBinding | `pods` | `list` |

**List access can reveal full object definitions to anyone holding the token.** PortPilot requests only server-rendered [Table responses](https://kubernetes.io/docs/reference/using-api/api-concepts/#table-fetches) from `/api/v1/nodes` and `/api/v1/namespaces/{namespace}/pods`. It requests partial metadata for immutable UIDs, which may also contain annotations. Annotations are discarded. No requests for Secrets, logs, exec, metrics, watch streams or full manifests are made. Servers without the required Table columns fail the check.

**Check setup and read** lists the two tables once. A successful check shows the selected namespace and row counts. On access denied, check the namespace, token expiry and both bindings. If pagination expires, repeat the read. A registered node may be unready. Ready describes cluster state. It does not establish network reachability. A pod’s Node column links to a returned node of that name within this cluster. A physical switch path needs independent evidence and an explicit cross-source association.

## Request boundaries and limitations

- Every connection uses the configured host, default macOS certificate checks, TLS 1.2 or newer and an ephemeral session. HTTP GET requests use header authentication. Home Assistant authenticates in a secure WebSocket message. The client disables cookies, response caching, shared credentials and redirects. URL parameters carry only fixed field selections, pagination numbers, Kubernetes continuation tokens and reporting intervals. PortPilot never contacts a device address from a response.
- The app does not provision accounts, exchange OAuth credentials, refresh tokens or perform test logins. Replace expired credentials in Keychain through the profile editor. A denied request, unexpected schema, invalid identifier or exceeded limit stops the read. A missing RouterOS LLDP menu returning HTTP 404 leaves the interface inventory available.
- Limits are 2 MiB per JSON response, 8 MiB per read, 24 GET requests, six pages per paged list and 4,096 port records. New requests stop after 60 seconds. A single request or Home Assistant session has a 20-second timeout. Home Assistant also limits areas to 512, devices to 511 and incoming entity records to 4,096. The diagram permits 511 remote stations plus this Mac, 1,024 links and 1 MiB of encoded map data. Use a smaller authorized scope or a [filtered JSON map](network.md#portpilot-map-format) if necessary.
- A reported client assignment can describe the port through which a client was seen. Intermediate equipment may remain hidden. Verification is offered only for an active Ethernet interface with a unique IPv4 match, a reported client association, no other listed association on that port and no known uplink, trunk or aggregate flag for that port. Confirm the client independently before linking it to this Mac.
- Controller data can age before retrieval. The observation time marks the start of the read. A snapshot combines separate requests and may reflect changes during collection. Vendor versions, permissions and deployment type affect which fields are returned. Firmware or client update indicators come from the provider. PortPilot performs no vulnerability lookup.

[Provider checks](../Tests/ProviderTests.swift) use synthetic HTTP and WebSocket messages. They exercise the nine adapters, request policies, pagination, malformed responses and graph conversion without contacting a real service or changing Keychain.
