# Explore the network diagram

Open **Network → Topology**, then choose an interface in the sidebar. When PortPilot only has local information, the diagram ends at the interface or the last reported neighbor. A short diagram does not mean the rest of the network is offline.

## Follow a cable in the sample

1. Select **Studio switch**. The inspector shows the reported switch ports. Its highlighted port 07 leads back through USB Ethernet and Desk dock to this Mac.
2. Select port **24** to visit Core switch, then port **08** to visit Studio router. Blue traces the selected path. Choose **Path** to show just those connections and **All** to restore the diagram.
3. Click the chevron beside Core switch to fold or reopen its branch. You can also double-click a device with children. Searching for `router` reveals the matching device and its ancestors across folded branches.
4. Select **Studio SSD** or **Serial adapter** below the dock. Choose **Inspect accessory** for its hardware history. Clear **Accessories** to hide other USB devices while keeping the selected network chain visible.
5. Switch to **Logical** and select **Build VM** or **Kubernetes**. The dashed connection represents its reported relationship to the Proxmox host. The gateway appears separately on the interface that reported it.

![Switch ports and the highlighted route in the simulated network](media/switch-ports.png)

## Navigate

| Goal | Control |
| --- | --- |
| Move around | Drag or swipe with two fingers to pan. Pinch, turn the mouse wheel or hold ⌘ while scrolling to zoom at the pointer. Use ⌘− and ⌘= from the keyboard. Click the percentage for actual size. |
| Fit the visible branches | Click **Fit** or press ⌘0. Large maps initially center on the selected device. |
| Find a device | Press ⌘F. Search names, roles, addresses, ports such as `Port 24`, speeds or evidence. Return cycles through matches. |
| Visit another device | Select it on the map or in the inspector. Use the **View** menu to move to the previous or next device, return to This Mac or expand all branches. |
| Show connected hardware | Toggle **Accessories** in the toolbar or **View → Show other accessories**. The option applies to the physical view. |
| Check the evidence | Press ⌘I for the inspector. The question mark opens the line legend. Each connection lists its source. |
| Make more room | The diagonal arrows toggle focus mode. Use **View → Toggle full screen** for the macOS full-screen window. |

The inspector starts closed in compact windows. Choose **View ports** or **Inspector**, click the selected name along the bottom edge, or press ⌘I to open it. On narrower windows the filter icon opens the View menu. Select a switch jack to visit its peer. Each jack represents one supplied link. A missing port number says nothing about whether that port exists or is free.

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

A report over 15 minutes old or more than a minute ahead of the clock is historical. A failed local refresh also marks retained values as historical. Amber and explicit text identify these cases. Availability, firmware, advisories, VLAN, power and utilization appear only when supplied. For import instructions, see [Network sources](network.md).

## Export a diagram

The **Export** button saves a local **SVG** of the visible branches, independent of pan and zoom. Search, disclosure and path isolation affect which branches are included. Each save starts redacted. The SVG uses generic role labels and numbers, with device relationships, evidence, status of historical observations and the selected path still visible. Review that structure before sharing.

The save panel can include names, port labels and link details for a private copy. Those fields can reveal addresses or identifying information. The export uses the diagram data directly and omits the inspector and the rest of the application window.
