<div align="center">

  <h1><img src="assets/icon.png" alt="Charger Watts icon" height="40" valign="middle"> Charger Watts</h1>

  <p>
    <img src="https://img.shields.io/badge/macOS-000000?logo=apple&logoColor=white" alt="macOS" />
    <img src="https://img.shields.io/badge/Bash-4EAA25?logo=gnubash&logoColor=white" alt="Bash" />
    <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-green.svg" alt="MIT License" /></a>
  </p>

  <p><strong>Plug in your Mac and get a notification with the actual charging wattage.</strong></p>

</div>

USB-C chargers can look identical while negotiating very different power. Charger Watts listens for a real battery-to-AC transition and tells you what the Mac is receiving once Power Delivery has settled.

<p align="center">
  <img src="assets/screenshot.png" alt="A Charger Watts notification showing a 45 W USB-C charger" />
</p>

It is a small per-user LaunchAgent: no Homebrew, no dependencies, no menu-bar process and no polling loop while nothing changes.

## Install

Requires macOS. Clone the repository and run:

```bash
git clone https://github.com/alarcia/charger-watts.git
cd charger-watts
./install.sh
```

The installer copies the runtime into `~/Library/Application Support/charger-watts`, registers `dev.alarcia.charger-watts`, and sends a test notification. You can move or delete the clone afterwards.

When macOS asks for permission, allow notifications from **Charger Watts**. If the test arrives only in Notification Centre, go to **System Settings → Notifications → Charger Watts** and select Banners or Alerts.

## How it works

`pmset -g pslog` emits power-source changes, so the watcher blocks on that stream instead of waking up to poll. On connection it reads `AdapterDetails` from `AppleSmartBattery` in IORegistry.

USB-C Power Delivery frequently ramps up in stages. The script samples every 200 ms until it sees the same non-zero wattage twice (up to five seconds), avoiding an early 15 W notification from a 96 W adapter. If a third-party charger does not expose `Watts`, it derives the value from voltage × current.

Notifications only fire on a real battery → AC change. A charger already attached at login, or after waking the Mac with the cable still connected, stays quiet.

## Commands

| Command | Description |
| --- | --- |
| `./charger-watts.sh status` | Print the current adapter details. |
| `./charger-watts.sh notify` | Send a notification for the adapter connected now. |
| `./charger-watts.sh watch` | Run the watcher in the foreground. |
| `./charger-watts.sh build` | Rebuild the notification app and icon. |

```console
$ ./charger-watts.sh status
Charger:      connected
Watts:        20 W
Voltage:      12,0 V
Current:      1,67 A
Name:         unknown
Manufacturer: unknown
Kind:         pd charger
```

## Configuration

Notifications are silent by default because macOS already chimes when a charger is connected. To add a sound, set `CHARGER_WATTS_SOUND` to a name from `/System/Library/Sounds` before running the script manually, or edit the installed script and restart the agent:

```bash
# ~/Library/Application Support/charger-watts/charger-watts.sh
SOUND="${CHARGER_WATTS_SOUND:-Glass}"

launchctl kickstart -k "gui/$(id -u)/dev.alarcia.charger-watts"
```

The notification copy is kept in the `TXT_*` variables at the top of that same file (Spanish by default). Run `./install.sh` again after changing the repository copy.

The small notification app is built locally so alerts use the charger icon rather than the Script Editor icon. Replace `assets/icon.pdf` with a 1024 × 1024 PDF and run `./charger-watts.sh build` to regenerate it.

## Troubleshooting

```bash
# Is it loaded?
launchctl print "gui/$(id -u)/dev.alarcia.charger-watts"

# Follow its log.
tail -f ~/Library/Logs/charger-watts.log

# Restart after editing the installed script.
launchctl kickstart -k "gui/$(id -u)/dev.alarcia.charger-watts"
```

## Uninstall

```bash
./uninstall.sh
```

This removes the LaunchAgent and installed runtime. The log at `~/Library/Logs/charger-watts.log` is kept.

---

<div align="center">
  <p>Built with ❤️ by <a href="https://github.com/alarcia">alarcia</a></p>
</div>
