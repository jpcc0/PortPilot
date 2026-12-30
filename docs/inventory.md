# Follow a device across sources

Open **Inventory** to search Mac accessories and reports retained for the selected environment. Filter by source or search for a name, alias, address, port, role or room. Press Return in search to focus the first match, then use the arrow keys to move through the list. **Inspect in Devices** opens the full hardware record.

## Try a path in the sample lab

1. Search for **Web service**. Select the pod to see its latest reported status and namespace.
2. Select **Worker 2** under **Reported relationships**. This placement comes from the simulated cluster.
3. Follow **Pi 2** under **Linked by you**. The lab includes an example association confirmed by a user. A cluster’s node name alone cannot identify this computer.
4. Choose **Locate port 02** to see its position on the Lab switch. The switch report independently supplies that assignment. **Show in Topology** opens the selected record’s own source map.

### What a relationship means

- A **controller** can report the port through which a client was seen. A shared port, trunk or aggregated link can make the direct socket uncertain.
- **LLDP** records what a neighbor advertised. A **logical** relationship can represent VM or pod placement, a controller’s parent identifier, or Home Assistant device membership.
- **Manual** labels and **inferred** edges remain identified as such. A Tailscale listing alone provides no physical link.

## Add or link records

In [Sources](providers.md), read an authorized inventory. Review the preview and use **Open in Topology** or **Show** to add its report to local history. The selected interface must have an address. Reported addresses and other details can be sensitive.

Use **Link record…** to select a current record from another source. Check the two records independently before choosing **Confirm link**. PortPilot keeps separate labels, observations and approvals. It does not infer a relationship from matching addresses or names. A record can have one direct link per other source. **Unlink** removes only the association. Unscoped and ambiguous records cannot be linked.

Use **Edit…** under Local notes to add an alias, room, owner or short note. Use **Approve…** to mark a local preference for this record. This does not approve a hardware version, certify identity or alter a saved setup. **Readiness** adds a required or optional device check for the active environment. Choose **Do not check** to remove that condition. A missing comparable report leaves the condition unverified.

## Read history carefully

Turn on **History** to include earlier sessions and expired reports. The **Reading** picker lists observations by their original timestamps. Where two comparable values differ, the inspector shows the previous and selected values together. Choosing a reading does not overwrite the current observation or approved baseline.

Inventory identity uses the environment, source scope, provider and station identifier. Unscoped imports stand alone. Within one session, a delayed older report cannot take precedence over newer evidence. A current report expires after 15 minutes. A missing record in a partial report remains historical and does not establish removal or disconnection. Reopen **Sources** to obtain a new reading.

Reports, labels, notes and associations stay in local history. Keep secrets out of labels and notes. Use history deletion to clear retained evidence. Forgetting a credential is a separate action in Sources.
