# Bluefy controller

Enable GitHub Pages in the repository settings under Pages, choosing **Deploy from a branch**, **main**, and **/docs**. Open the published HTTPS address in Bluefy and tap Connect bed. Select the bed advertising the Fuzion service and allow Bluetooth access. Disconnect other controllers first.

The controller mirrors the Swift codec and uses the session read and BamKey notification/readback sequence. The configuration characteristic is discovered for diagnostics. No fixed token is written. The hardware exchange has not been tested on a physical bed. Inspect the debug log if a command fails. Thermal controls require successful module detection.

Settings and schedules are stored locally in the browser. Nightstand mode requests a screen wake lock when supported. iOS may suspend JavaScript or revoke a lock, and browser reconnection may require another tap. Overnight schedules and pressure adjustments are best effort while the page is visible and connected. Keep the phone powered and Bluefy in the foreground. Pressure automation polls every 15 minutes, checks drift of at least five points, and limits adjustments to once per side per 30 minutes. It also re-sends targets every two hours between 10 PM and 6 AM.

Base movement sends a stop on pointer release or cancellation. Keep the bed area clear and use Stop movement if needed. Bluetooth latency can delay delivery. Test controls while awake before enabling automation.
