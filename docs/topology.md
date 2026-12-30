# Explore the network diagram

Choose **Topology** from the sidebar or **Network topology** from the menu bar popover. Select an interface using the name at the top of the workspace. With only local information the path can end at the adapter. A short diagram says nothing about the reachability of other machines.

## Follow a cable in the sample

1. Start [Home Lab](network.md#try-the-sample-lab). In **Connection**, the switch face lists 16 reported ports and eight active ports. Select **Saved** for port 07 and **Current** for port 14. Port 12 shows the NAS. For a keyboard-friendly alternative, choose **Port list**.
2. Open **Topology → Physical**. Select **Lab switch** and press ⌘I if the inspector is hidden. Port 16 leads to **Core switch** on its port 04. From Core switch, follow port 08 to the router. Choose **Path** to isolate the route and **All** to restore other branches.
3. Fold the switch with its chevron or double-click a branch. Search for `router` and press Return to reveal a match. Use the inspector to follow individual hops back to the Mac.
4. Select **Studio SSD** or **Serial adapter** beneath the dock. Choose **Inspect accessory** for its device record. Clear **Accessories** to hide other USB branches. An SSD connected to the dock does not become an Ethernet client.
5. Switch to **Logical** to inspect the gateway and virtual relationships. The Proxmox host's connections to **Build VM** and **Kubernetes** indicate reported placement. To follow the separate cluster report, use [Inventory](inventory.md#try-a-path-in-the-sample-lab).

The original Desk dock sample and the image below use a separate **Studio switch** report with an uplink on port 24. The lab's 16-port report has a different layout.

![Simulated Core switch inspector with reported ports and a path back to the Mac](media/switch-ports.png)

## Navigate

| Goal | Control |
| --- | --- |
| Move around | Drag or swipe with two fingers to pan. Pinch, turn the mouse wheel or hold ⌘ while scrolling to zoom at the pointer. Use ⌘− and ⌘= from the keyboard. Click the percentage for actual size. |
| Fit the visible branches | Click **Fit** or press ⌘0. Large maps initially center on the selected device. |
| Find a device | Press ⌘F. Search names, roles, addresses, ports such as `Port 12`, speeds or evidence. Return cycles through matches. |
| Visit another device | Select it on the map or in the inspector. Use **View** to move between matches (⌘[ and ⌘]), return to This Mac or expand all branches. |
| Show connected hardware | Toggle **Accessories** in the toolbar or **View → Show other accessories**. The option applies to the physical view. |
| Check the evidence | Press ⌘I for the inspector. The question mark opens the line legend. Each connection lists its source. |
| Make more room | The diagonal arrows toggle focus mode. Use **View → Toggle full screen** for the macOS full-screen window. |

The inspector starts closed in compact windows. Choose **View ports** or **Inspector**, click the selected name along the bottom edge, or press ⌘I to open it. On narrower windows the filter icon opens the View menu. Select a reported link in the switch inspector to visit its peer. A missing port says nothing about whether a socket exists or is free.

## Three views of a port

- **Connection** combines supplied port records and visible endpoints. A numbered grid requires a contiguous set of reported numbers starting at 1, with no more than 96 ports. The eight-column grid is a navigation aid. It cannot establish chassis layout. The list also works with sparse, named and larger inventories. Use arrow keys in the grid or tab through port buttons.
- **Topology** shows relationships from the open map. An inspector link can identify a peer without describing every jack on a switch. Use ⌘I to compare the inspector with the selected path.
- **Inventory** retains readings across sources. Choose **Locate port** on an eligible record to open that assignment in Connection. For a historical record, inspect the original source and date before looking for a current reading. If a port carries competing clients or a trunk, check the source report before identifying the socket.

## Read the evidence

**Physical** shows local hardware and supplied connections. PortPilot can show the dock and adapter when exactly one current USB accessory lists the selected BSD interface and its parent chain is intact. Other connected accessories appear below their observed parents. They do not become network endpoints. The USB rate describes the USB bus. The interface media rate describes local negotiation. Controller speeds belong to the reported links. None of these rates measures throughput.

**Logical** shows configured gateways, virtual relationships, reported uplinks to those relationships, and separate tailnet devices when provided. A matching address alone never creates a cable or combines a gateway with a reported router. Unconnected groups can be valid inventories with no reported path from this Mac.

| Source | Meaning |
| --- | --- |
| Observed | Local macOS interface or hardware association |
| Controller | Connection in an imported report or controller snapshot |
| LLDP | Advertised neighbor relationship, either local or supplied |
| Manual | Operator-supplied connection, labeled as manual when used in a path |
| Logical | Configured route or virtual relationship |
| Inferred | Unverified link, excluded from paths and optionally hidden in **View** |

The diagram chooses a shortest path through observed, controller and LLDP connections first. Manual or logical links can extend it when needed and receive their own path label. Redundant links remain visible on the map. Folding follows the displayed tree. A highlighted path describes the evidence in a snapshot. It cannot establish where packets traveled.

A map over 15 minutes old or more than a minute ahead of the clock is historical. A failed local refresh also marks retained values as historical. Amber and explicit text identify these cases. Availability, firmware, advisories, VLAN, power and utilization appear only when supplied. See [map imports](network.md#portpilot-map-format) for evidence and scope requirements.

![Simulated logical layer with routing and host relationships](media/logical.png)

## Export a diagram

The **Export** button saves a local **SVG** of the visible branches, independent of pan and zoom. Search, disclosure and path isolation affect which branches are included. Each save starts redacted. The SVG uses generic role labels and numbers, with device relationships, evidence, status of historical observations and the selected path still visible. Review that structure before sharing.

The save panel can include names, port labels and link details for a private copy. Those fields can reveal addresses or identifying information. The export uses the diagram data directly and omits the inspector and the rest of the application window.
