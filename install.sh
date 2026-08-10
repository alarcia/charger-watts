#!/bin/bash
#
# Install charger-watts as a per-user LaunchAgent so it starts at login and
# keeps running in the background.

set -euo pipefail

readonly LABEL="dev.alarcia.charger-watts"
readonly REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly SOURCE_SCRIPT="$REPO_DIR/charger-watts.sh"
readonly SOURCE_ICON="$REPO_DIR/assets/icon.pdf"
readonly APP_SUPPORT="$HOME/Library/Application Support/charger-watts"
readonly SCRIPT="$APP_SUPPORT/charger-watts.sh"
readonly PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
readonly LOG="$HOME/Library/Logs/charger-watts.log"
readonly DOMAIN="gui/$(id -u)"

[[ "$(uname -s)" == "Darwin" ]] || { echo "charger-watts only runs on macOS." >&2; exit 69; }
[[ -f "$SOURCE_SCRIPT" ]] || { echo "Missing $SOURCE_SCRIPT" >&2; exit 1; }
[[ -f "$SOURCE_ICON" ]] || { echo "Missing $SOURCE_ICON" >&2; exit 1; }

mkdir -p "$HOME/Library/LaunchAgents" "$(dirname "$LOG")" "$APP_SUPPORT/assets"

# The LaunchAgent must survive moving or deleting the clone after installation.
install -m 755 "$SOURCE_SCRIPT" "$SCRIPT"
install -m 644 "$SOURCE_ICON" "$APP_SUPPORT/assets/icon.pdf"

# Build the little app that posts the notifications, so they carry the charger
# icon instead of the Script Editor one. Rebuilt on every install to pick up
# changes to assets/icon.pdf.
"$SCRIPT" build || echo "Continuing without it." >&2

cat > "$PLIST" <<PLIST_EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>Label</key>
	<string>$LABEL</string>
	<key>ProgramArguments</key>
	<array>
		<string>/bin/bash</string>
		<string>$SCRIPT</string>
		<string>watch</string>
	</array>
	<key>RunAtLoad</key>
	<true/>
	<key>KeepAlive</key>
	<true/>
	<key>ThrottleInterval</key>
	<integer>10</integer>
	<key>ProcessType</key>
	<string>Background</string>
	<key>StandardOutPath</key>
	<string>$LOG</string>
	<key>StandardErrorPath</key>
	<string>$LOG</string>
</dict>
</plist>
PLIST_EOF

# Replace any previous copy, then start it.
launchctl bootout "$DOMAIN/$LABEL" 2>/dev/null || true
launchctl bootstrap "$DOMAIN" "$PLIST"
launchctl enable "$DOMAIN/$LABEL"
launchctl kickstart -k "$DOMAIN/$LABEL"

echo "Installed $LABEL"
echo "  script: $SCRIPT"
echo "  agent:  $PLIST"
echo "  log:    $LOG"
echo

# Fire one notification now: the first one is what makes macOS ask whether
# Charger Watts may notify you, and that prompt is easy to miss hours later
# when a charger happens to be plugged in.
"$SCRIPT" notify >/dev/null 2>&1 || true

echo "A test notification was just sent."
echo
echo "If macOS asked whether \"Charger Watts\" may send notifications, say yes."
echo "If nothing appeared at all, open System Settings > Notifications >"
echo "Charger Watts and turn them on — with the style set to Banners or Alerts,"
echo "since \"None\" still files them away silently in Notification Center."
