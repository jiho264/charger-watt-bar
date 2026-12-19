# charger-watt-bar

macOS menu bar app (`ChargerWatt.app`) showing the charger input power in watts. **Public** repo (github.com/jiho264/charger-watt-bar): no personal data, server names or e-mail addresses; commits use the GitHub noreply identity set in the repo's local git config.

The copy in use is `~/Applications/ChargerWatt.app`, installed from this folder by `./install.sh`. After changing code, run `./install.sh`, then commit and push.

- Source: `main.swift` (AppKit), `smc.swift` (SMC reader), `graph.swift` (5-minute graph in the menu, kept in memory only), no dependencies. Refreshes every 2 s.
- Power comes from live SMC keys: `PDTR` input W, `PSTR` system W (= battery draw when unplugged), `VD0R`/`ID0R` input V/A.
- `AppleSmartBattery` (IORegistry) gives plugged-in state, charger rating, charge level and, while plugged in, battery W. macOS refreshes its power values only about once a minute, so do not use them for the live readout.
- Menu bar: `POWER IN` + charger input when plugged in (even if not charging); `BATTERY` + battery draw when unplugged. All text is green on charger power, yellow while the battery is used (unplugged, or plugged in with negative battery W; that registry value is ignored for 70 s after plugging in because it is stale then).
- Permissions: App Sandbox with one exception (`iokit-user-client-class: AppleSMCClient`); no network, files or admin rights.
- Build: `./build.sh` (into `build/`). Install and run: `./install.sh` (quits the running app, enables Start at Login).
- Test: `build/ChargerWatt.app/Contents/MacOS/ChargerWatt --print` prints one reading; compare with `ioreg -rn AppleSmartBattery` (which may lag by a minute).
- Autostart: its own "Start at Login" menu item. The sibling `claude-usage-bar` follows this app's menu bar text sizes.
- Not yet verified by eye: after a real unplug and replug (green again within the 70 s rule), and in dark mode.
