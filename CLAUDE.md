# charger-watt-bar

macOS menu bar app (`ChargerWatt.app`) showing the CPU temperature and, to its right, the charger input power in watts. **Public** repo (github.com/jiho264/charger-watt-bar): no personal data, server names or e-mail addresses; commits use the GitHub noreply identity set in the repo's local git config.

The copy in use is `~/Applications/ChargerWatt.app`, installed from this folder by `./install.sh`. After changing code, run `./install.sh`, then commit and push.

- Source: `main.swift` (AppKit), `smc.swift` (SMC reader), `graph.swift` (5-minute graph in the menu, kept in memory only), no dependencies. Refreshes every 2 s.
- Power comes from live SMC keys: `PDTR` input W, `PSTR` system W (= battery draw when unplugged), `VD0R`/`ID0R` input V/A.
- While plugged in, battery W is SMC `B0AP` (mW, signed, negative when discharging).\n- CPU temperature: the hottest of the M4 core sensors (`cpuTemperatureKeys`, from exelban/stats); menu also shows their average. Other chips need their own keys and show no temperature.\n- `AppleSmartBattery` (IORegistry) gives plugged-in state, charger rating and charge level. macOS refreshes its power values only about once a minute and they stay old after a wake or plug-in (this showed false yellow after unlocking), so do not use them.
- Menu bar: `POWER IN` + charger input when plugged in (even if not charging); `BATTERY` + battery draw when unplugged. All text is green on charger power, yellow while the battery is used (unplugged, or plugged in with battery W below -0.5).
- Permissions: App Sandbox with one exception (`iokit-user-client-class: AppleSMCClient`); no network, files or admin rights.
- Build: `./build.sh` (into `build/`). Install and run: `./install.sh` (quits the running app, enables Start at Login).
- Test: `build/ChargerWatt.app/Contents/MacOS/ChargerWatt --print` prints one reading; compare with `ioreg -rn AppleSmartBattery` (which may lag by a minute).
- Autostart: its own "Start at Login" menu item. The sibling `claude-usage-bar` follows this app's menu bar text sizes.
- Not yet verified: a nonzero `B0AP` while plugged in (sign follows the Linux macsmc-power driver), the colors after a real unplug and replug or an unlock, and dark mode.
