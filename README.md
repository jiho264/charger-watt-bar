# charger-watt-bar

A tiny macOS menu bar app that shows how many watts your MacBook is taking from the charger right now.

| State | Menu bar shows |
|---|---|
| Plugged in | `POWER IN` and the measured charger input |
| On battery | `BATTERY` and the power the Mac is drawing |

Click it for a graph of the last five minutes (blue on the charger, orange on battery), voltage and current, the charger rating and type (such as USB PD), the negotiated and offered voltages, charge level, **Start at Login** and **Quit**.

## Install

Needs macOS 13 or later and the Xcode Command Line Tools (`xcode-select --install`).

```sh
git clone https://github.com/jiho264/charger-watt-bar.git
cd charger-watt-bar
./install.sh
```

This builds the app, copies it to `~/Applications`, enables Start at Login and launches it.
Update with `git pull && ./install.sh`.

To uninstall, turn off **Start at Login** in the menu, choose **Quit**, and delete `~/Applications/ChargerWatt.app`.

## How it works

Power values are read every 2 seconds from the SMC sensors (`PDTR`, `PSTR`, `VD0R`, `ID0R`, `B0AP`).
On M4 Macs the left side of the menu bar item shows the hottest CPU core sensor (orange from 85 °C, red from 95 °C).
The plugged-in state, charger rating and charge level come from the `AppleSmartBattery` registry entry, as do the charger type and voltage list.

## Permissions

The app runs in the App Sandbox with one exception, which lets it open the SMC (`AppleSMCClient`) to read the sensors.
It only reads. It asks for no admin rights and has no network or file access.

## Limits

- Tested on a MacBook Air (M4) with macOS 27. Other models and Intel Macs are untested.
- Made for laptops. SMC keys are not a documented Apple API, so a macOS update or another model may show `?W`.

## License

MIT
