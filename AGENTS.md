# Agent Instructions

## Project
- Charger Watts reports USB-C charger wattage in a macOS notification.
- Runtime: `charger-watts.sh`; setup/removal: `install.sh`, `uninstall.sh`; artwork: `assets/`.
- No CI, dependency manifest, or test suite exists.

## Commands
- Check shell syntax: `bash -n charger-watts.sh install.sh uninstall.sh`.
- Show help/version: `./charger-watts.sh --help`; `./charger-watts.sh --version`.
- Read current adapter state: `./charger-watts.sh status`.
- Run the watcher in the foreground: `./charger-watts.sh watch`.
- Install/update or remove: `./install.sh`; `./uninstall.sh`.
- Rebuild the notifier app: `./charger-watts.sh build`.
- No linter or formatter is configured; use the syntax check for shell changes.
- Install, uninstall, and build modify files under `~/Library` or the LaunchAgent; run them only when the task requires it.

## Decisions
- Keep `charger-watts.sh` compatible with macOS Bash 3.2; do not use Bash 4 features.
- Use macOS-provided tools; add no third-party dependencies or package manager.
- Keep installed files in the existing per-user `~/Library` locations; add no data store.
- Before finishing, run the syntax check and relevant safe commands; report results.
