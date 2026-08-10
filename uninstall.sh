#!/bin/bash
#
# Stop charger-watts and remove its installed files. The log is left in place.

set -euo pipefail

readonly LABEL="dev.alarcia.charger-watts"
readonly PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
readonly APP_SUPPORT="$HOME/Library/Application Support/charger-watts"
readonly DOMAIN="gui/$(id -u)"

[[ "$(uname -s)" == "Darwin" ]] || { echo "charger-watts only runs on macOS." >&2; exit 69; }

launchctl bootout "$DOMAIN/$LABEL" 2>/dev/null || true
rm -f "$PLIST"
rm -rf "$APP_SUPPORT"

echo "Removed $LABEL"
echo "The log at $HOME/Library/Logs/charger-watts.log was kept."
