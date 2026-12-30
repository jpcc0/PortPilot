# Replay a connection

Select an interface and open **Activity**. The ordinary live chart reads local interface counters while Activity is open and PortPilot is active. To capture the next interruption, choose **Enable replay**. The recording starts now. PortPilot cannot reconstruct a period before you enabled replay.

The selected interface stays pinned even if you inspect another device, switch to another window or close the window. The app must remain running. **Keep** sets the rolling window to 1, 5 or 15 minutes. Reducing retention discards older data immediately. Increasing it allows the buffer to grow again. Select **Pause** to stop new counter reads and event recording. Paused data still expires. Select **Resume** to begin another segment.

Select an event, click the plot or use the time slider and arrow keys. **Latest** follows the end of the recording. The solid blue and dashed amber traces show receive and transmit rates from local byte counters. They include all traffic on that interface. Negotiated Ethernet and USB speeds are separate. **Show current traffic rates in the menu bar** follows the live counters even while you inspect earlier readings. Moving the cursor cannot edit an approval.

## Reading a gap

A blank interval means no rate is available. PortPilot needs two valid readings from the same interface. Sleep, a pause, missing counters, counter rollback, a new interface index, a change to the interface configuration timestamp or a sampling delay over four seconds starts a new segment. Earlier segments remain visible until they expire. A gap is never counted as zero traffic.

The event list records observed link rates, changes to the macOS primary route and accessory transitions. Times indicate when PortPilot observed the change. Two events appearing together cannot establish a cause. A switch of the default route does not establish where every app or VPN sends traffic.

## Scope and deletion

Replay is off at launch. Its optional sampler requests one selected interface's cumulative counters roughly once per second. The buffer keeps at most 900 aggregate intervals and 256 event markers in memory. Apart from the current counter anchor it keeps byte deltas, timing, rates and short event labels. It stores no packets, destination addresses or device-supplied names. There is no replay file, export or cloud service.

**Stop and clear** discards this recording and turns off replay. Changing environments, switching between live and sample mode, or quitting also clears it. Normal hardware history, baselines and incidents are independent. Clearing a replay leaves those records intact.

For a deterministic example, open **Activity** in the sample lab and choose **Try replay**. The simulated history includes a gap and a slower link. It uses the real rate calculation with synthetic counters and starts no live counter reader.
