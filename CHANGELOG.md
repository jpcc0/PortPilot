# PortPilot changelog

[Install from source](README.md#install-on-your-mac) · [Upgrade an existing copy](docs/troubleshooting.md#update-an-existing-copy) · [Search Help](https://jpcc0.github.io/PortPilot/help/)

## 1.6.0 (build 9) · December 31, 2026

### Find a connection and check a fix

- **Connection** opens on your Mac’s route. Select a different interface to inspect it without changing the default route shown in the menu bar.
- Save a working setup, compare it with the current reading and choose **Check again** after a change. A missed check, conflicting switch report or disconnected port leaves recovery unverified.
- Open **Go to…** with Shift–Command–P to find workspaces and actions. The menu bar shows when the route was checked and distinguishes historical findings from current readings.
- In **Inventory**, select a service and press Command–T. Follow its reported host, any confirmed device association and independent switch evidence. The trace explains where the evidence stops.
- **Thunderbolt** shows named ports, ties and unknown limits. **Find a port** checks for a stable starting point before you connect an accessory and asks you to confirm the label.

### Customize the app

- Choose Liquid Glass or Solid and System, Light or Dark in **Settings → Appearance**. Changes in the sample stay separate from saved preferences.
- Native Liquid Glass requires macOS 26 or later and a compatible build SDK. Other systems use standard material. Reduce Transparency and Increase Contrast select solid backgrounds.
- Try the [interactive lab](https://jpcc0.github.io/PortPilot/#lab) or search the illustrated Help center for setup instructions, shortcuts and troubleshooting.

### Reliability and upgrades

- Preserved the selected switch port and trace step when navigating between views. Closing the sample window keeps its simulated services available.
- Shared fresh traffic readings between Connection and replay. Moved inventory indexing for readiness checks off the main thread.
- Added checks for tool versions and destination conflicts before installation. An interrupted upgrade preserves unexpected files and the previous app for recovery.
- Apple silicon and macOS 13 or later remain supported. Quit PortPilot and back up your history before upgrading. This release is available as source. Local ZIPs use ad hoc signing for testing.

## 1.5.0 (build 7) · December 30, 2026

- Introduced Thunderbolt port comparison, a guided physical socket check, local port labels and a simulated Thunderbolt workspace.

[View the 1.5.0 source](https://github.com/jpcc0/PortPilot/tree/696e5ee7e8e654bdfce54e379129cd4481011d22)
