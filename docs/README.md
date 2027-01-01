# Bluefy controller

Enable GitHub Pages in the repository settings under Pages, choosing **Deploy from a branch**, **main**, and **/docs**. Open the published HTTPS address in Bluefy and tap Connect bed. Select the bed advertising the Fuzion service and allow Bluetooth access. Disconnect other controllers first.

The controller mirrors the Swift codec and uses the session read and BamKey notification/readback sequence. The configuration characteristic is discovered for diagnostics. No fixed token is written. The hardware exchange has not been tested on a physical bed. Inspect the debug log if a command fails. Thermal controls require successful module detection.

Settings and schedules are stored locally in the browser. Nightstand mode requests a screen wake lock when supported. iOS may suspend JavaScript or revoke a lock, and browser reconnection may require another tap. Overnight schedules and pressure adjustments are best effort while the page is visible and connected. Keep the phone powered and Bluefy in the foreground. Pressure automation polls every 15 minutes, checks drift of at least five points, and limits adjustments to once per side per 30 minutes. It also re-sends targets every two hours between 10 PM and 6 AM.

Base movement sends a stop on pointer release or cancellation. Keep the bed area clear and use Stop movement if needed. Bluetooth latency can delay delivery. Test controls while awake before enabling automation.

## iPad Wi-Fi bridge

Install the iPad hub IPA from the GitHub Actions build with SideStore. The iPad app connects to the bed over Bluetooth and serves this same control page through a local Network.framework listener on port 8080. Open Setup & Diagnostics on the iPad and copy its private home Wi-Fi address to Safari on your phones. The address contains a random access key and should only be shared with people who should control the bed.

Keep the iPad app open and plugged in. Nightstand offers an optional dim display mode that restores the previous brightness when you leave. iPadOS can suspend the listener after the app is locked or moved to the background. The browser checks the iPad every 15 seconds while open. The listener has no continuous polling loop.

The separate iPad hub IPA omits the Watch app and Watch widget extensions to use fewer free signing app IDs. The full IPA still includes them. Both IPA files are unsigned until a sideloading tool signs them on the device.
