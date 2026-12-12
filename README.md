<div align="center">

  <h1><img src="assets/icon.png" alt="Charger Watts icon" height="40" valign="middle"> Charger Watts</h1>

  <p>
    <a href="https://www.apple.com/macos/"><img src="https://img.shields.io/badge/macOS-000000?logo=apple&logoColor=white" alt="macOS" /></a>
    <a href="https://www.gnu.org/software/bash/"><img src="https://img.shields.io/badge/Bash-4EAA25?logo=gnubash&logoColor=white" alt="Bash" /></a>
    <a href="https://developer.apple.com/library/archive/documentation/AppleScript/Conceptual/AppleScriptLangGuide/"><img src="https://img.shields.io/badge/AppleScript-555555?logo=apple&logoColor=white" alt="AppleScript" /></a>
    <a href="https://developer.apple.com/library/archive/documentation/MacOSX/Conceptual/BPSystemStartup/Chapters/CreatingLaunchdJobs.html"><img src="https://img.shields.io/badge/launchd-555555" alt="launchd" /></a>
    <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-green.svg" alt="MIT License" /></a>
  </p>

  <p><strong>Plug in your Mac and get a notification with the actual charging wattage</strong></p>

  <p>
    <img width="725" alt="Charger Watts notification showing a 45 W USB-C charger" src="assets/screenshot.png" />
  </p>

</div>

## About

USB-C charger labels show maximum output, but the power negotiated with a Mac
can be lower or ramp up after connection. Charger Watts watches that
negotiation and reports the resulting wattage, voltage, and current in a
macOS notification.

A per-user background watcher reacts to a change from battery to AC power.
The project has no menu bar interface or recurring polling loop.

## How it works

- `pmset -g pslog` provides a stream of power source changes, so the watcher
  can wait for events while idle.

- After connection, the script samples adapter readings every 200 ms until
  it sees the same non-zero wattage twice, or five seconds pass.

- It reads adapter details from IORegistry and calculates watts from voltage
  and current when the adapter does not report watts directly.

- Notifications fire on a battery-to-AC transition. A charger already
  connected at login or wake does not trigger one.

- A small AppleScript applet posts notifications with the Charger Watts icon.

## Stack

- **Bash 3.2** uses the shell included with macOS and keeps the watcher free
  of third-party runtime dependencies.

- **`pmset` and IORegistry** provide power events and adapter readings
  without periodic polling.

- **`launchd`** starts the per-user watcher at login and keeps it running in
  the background.

- **AppleScript** lets a locally compiled notification app use the project
  icon instead of the Script Editor icon.

## How it was built

Design, architecture, feature decisions, code review and testing are not
delegated. AI coding agents write most of the implementation, working from
those decisions and the rules in [AGENTS.md](AGENTS.md).

---

<div align="center">
  <p>Built with ❤️ by <a href="https://github.com/alarcia">alarcia</a></p>
</div>
