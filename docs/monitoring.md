# Keep PortPilot up to date

## Start once

Open **PortPilot** from your Applications folder. If you keep a checkout instead, run `./scripts/setup` from its root. Look for the small port icon in the menu bar. You can close the main window and keep using the menu.

For a fresh install with automatic startup, use `./scripts/setup --install --login`. For an existing installation, open **PortPilot → Settings** (⌘,) and turn on **Open PortPilot at login**. If approval is pending, use **Login Items…** to review it in System Settings. [Login steps and status command](build.md#start-at-login)

When macOS marks an opening as a login launch, PortPilot starts in the menu bar. Opening the app yourself shows the window. A second live copy asks the existing monitor to open its window. A separate demo can stay open without writing to live history.

## Read the status

Click the status at the bottom of the sidebar for the last successful observation from each source. The menu bar shows the default route’s network observation time. **Device check missed** flags a separate hardware failure. The menu can show **Historical** for a previous finding even if the current route matches the reference.

| Status | What to do |
| --- | --- |
| Checking… | Wait for the initial local readings. |
| Auto · 30s | Automatic checks are running. Change the interval in **Settings → Refresh this Mac**. |
| Check missed | Open the status to see which source needs attention. Choose **Refresh now** or wait for the next check. Examine permission or hardware messages if this continues. |
| Sample readings | You are using isolated examples. Use **Simulate** to advance them or **Use this Mac** to return to live readings. |
| Saved | This is a dated reference. Select **Current** to see the latest comparison. |

Local changes trigger reads as macOS reports them. A scheduled check covers changes the system did not announce. The default interval is 30 seconds. You can select 15 seconds, 1 minute or 5 minutes. Opening the menu or returning to the window requests a check if local readings are over three seconds old. macOS can postpone timers, especially during sleep or energy saving. PortPilot pauses checks during sleep and requests both sources again on wake.

## When a value is missing

- **Devices and network settings** have independent clocks. A failed read marks that source unavailable immediately. If a successful reading is overdue by more than ten seconds beyond the chosen interval, PortPilot marks it on the next expiry check. An empty, successful scan means no matching devices were observed. A failed scan cannot prove a disconnect.
- **Connection** samples the selected interface’s byte counters every second while the live window is active. A gap, reset or missing counter clears the displayed rate. **Activity → Enable replay** is a separate, explicit option that can continue in the background. When replay is recording that interface, Connection uses the same counter readings and waits for a fresh interval after you return.
- **Switches and other sources** carry their own timestamps. A local refresh never reissues a controller request or rereads an imported file. Reports, LLDP readings and service lists older than 15 minutes are excluded from current comparisons. Read the authorized source again or load an updated report. Local freshness cannot prove that a remote problem was fixed.
- **Check again** in a review compares new local evidence with the chosen approved version. A missing or incomparable observation leaves the result unverified. Automatic checks never approve changes.

Try this with **Try sample lab → Simulate → Miss a network check → Retry sample check**. The saved setup remains intact. The retry shows port 14 at 100 Mb/s. Select **Review changes → Check again**, then **Simulate fix → Check again**.

## Stop or remove monitoring

**Quit PortPilot** (⌘Q) stops local monitoring. Disable **Open PortPilot at login** to prevent startup at the next sign-in. Login startup does not restart a quit app during the current session. See [privacy and removal](../README.md#privacy-and-removal) for local history and credential deletion.
