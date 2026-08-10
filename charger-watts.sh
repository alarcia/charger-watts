#!/bin/bash
#
# charger-watts — show the negotiated wattage in a notification whenever a
# charger is plugged into the Mac.
#
# Usage:
#   charger-watts.sh watch    stream power events and notify on connect (default)
#   charger-watts.sh status   print the current adapter details and exit
#   charger-watts.sh notify   notify for the currently connected adapter and exit
#   charger-watts.sh build    rebuild the notifier app bundle and exit
#   charger-watts.sh version  print the installed version and exit
#
# `watch` is what the LaunchAgent runs. It listens to `pmset -g pslog`, which
# emits a line whenever the power source changes, so the script sits idle
# instead of polling.

set -uo pipefail

readonly LABEL="dev.alarcia.charger-watts"
readonly VERSION="1.0.0"

# macOS puts the posting app's icon on a notification, so the alerts are sent
# through a tiny bundle of our own instead of `osascript` — otherwise they show
# up wearing the Script Editor scroll.
readonly SELF_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly APP_SUPPORT="$HOME/Library/Application Support/charger-watts"
readonly APP="$APP_SUPPORT/Charger Watts.app"
readonly ICON_SRC="$SELF_DIR/assets/icon.pdf"

# Notification sound. Empty means silent — macOS already chimes on connect.
# Any name from /System/Library/Sounds works, e.g. "Glass" or "Tink".
SOUND="${CHARGER_WATTS_SOUND:-}"

# ---------------------------------------------------------------------------
# Notification strings. Edit these to change the wording of the alerts.
# ---------------------------------------------------------------------------
readonly TXT_CONNECTED="Cargador conectado"
readonly TXT_UNKNOWN_POWER="No se ha podido leer la potencia"
readonly TXT_NO_CHARGER="No hay ningún cargador conectado"

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

log() {
  printf '%s %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*" >&2
}

require_macos() {
  if [[ "$(uname -s)" != "Darwin" ]]; then
    echo "charger-watts only runs on macOS." >&2
    return 69
  fi
}

# Read one key out of a plist supplied on stdin. Prints nothing if absent.
plist_get() {
  printf '%s' "$1" | plutil -extract "$2" raw -o - - 2>/dev/null
}

# Coerce a plist value to a non-negative integer, so arithmetic comparisons
# never blow up on odd values. Truncates rather than concatenating digits: a
# value of "96.5" has to read as 96, not 965.
digits_only() {
  local v="${1%%.*}"
  v="${v//[^0-9]/}"
  printf '%s' "${v:-0}"
}

# Spanish decimal separator.
comma() {
  printf '%s' "${1/./,}"
}

# ---------------------------------------------------------------------------
# Adapter state
#
# read_adapter populates these globals from the IORegistry:
#   ADP_CONNECTED  yes | no
#   ADP_WATTS      integer watts (0 when unknown)
#   ADP_VOLTS      formatted volts, e.g. "20,0" (empty when unknown)
#   ADP_AMPS       formatted amps,  e.g. "4,80" (empty when unknown)
#   ADP_NAME       adapter name, Apple chargers only (may be empty)
#   ADP_MFR        manufacturer (may be empty)
#   ADP_DESC       adapter kind, e.g. "pd charger" (may be empty)
# ---------------------------------------------------------------------------

read_adapter() {
  ADP_CONNECTED="no"
  ADP_WATTS=0
  ADP_VOLTS=""
  ADP_AMPS=""
  ADP_NAME=""
  ADP_MFR=""
  ADP_DESC=""

  local plist
  plist="$(ioreg -rn AppleSmartBattery -a 2>/dev/null)"
  [[ -n "$plist" ]] || return 1

  [[ "$(plist_get "$plist" 0.ExternalConnected)" == "true" ]] && ADP_CONNECTED="yes"

  local mv ma
  mv="$(digits_only "$(plist_get "$plist" 0.AdapterDetails.AdapterVoltage)")"
  ma="$(digits_only "$(plist_get "$plist" 0.AdapterDetails.Current)")"
  ADP_WATTS="$(digits_only "$(plist_get "$plist" 0.AdapterDetails.Watts)")"
  ADP_NAME="$(plist_get "$plist" 0.AdapterDetails.Name)"
  ADP_MFR="$(plist_get "$plist" 0.AdapterDetails.Manufacturer)"
  ADP_DESC="$(plist_get "$plist" 0.AdapterDetails.Description)"

  # Third-party chargers often omit Watts — derive it from V x A instead.
  if [[ "$ADP_WATTS" -eq 0 && "$mv" -gt 0 && "$ma" -gt 0 ]]; then
    ADP_WATTS="$(awk -v mv="$mv" -v ma="$ma" 'BEGIN { printf "%.0f", (mv * ma) / 1000000 }')"
  fi

  [[ "$mv" -gt 0 ]] && ADP_VOLTS="$(comma "$(awk -v mv="$mv" 'BEGIN { printf "%.1f", mv / 1000 }')")"
  [[ "$ma" -gt 0 ]] && ADP_AMPS="$(comma "$(awk -v ma="$ma" 'BEGIN { printf "%.2f", ma / 1000 }')")"

  return 0
}

# USB-C Power Delivery negotiates in steps, so the wattage right after a
# connect can be low or missing. Sample until it holds the same non-zero value
# twice in a row, or give up after ~5s and report whatever we have.
settle_adapter() {
  local prev=-1 i
  for ((i = 0; i < 25; i++)); do
    read_adapter || return 1
    [[ "$ADP_CONNECTED" == "yes" ]] || return 1   # unplugged mid-negotiation
    if [[ "$ADP_WATTS" -gt 0 && "$ADP_WATTS" -eq "$prev" ]]; then
      return 0
    fi
    prev="$ADP_WATTS"
    sleep 0.2
  done
  [[ "$ADP_WATTS" -gt 0 ]]
}

# ---------------------------------------------------------------------------
# Notifier app
#
# A notification is always drawn with the icon of the app that posted it, and
# that is not something the AppleScript can override. So the alerts are posted
# by a minimal applet we compile ourselves and dress with assets/icon.pdf.
#
# The applet takes its text from a payload file dropped on it (one field per
# line), because compiled applets do not receive command line arguments.
# ---------------------------------------------------------------------------

# Render assets/icon.pdf into the .icns the bundle expects.
build_icon() {
  local dest="$1" work="$2"

  [[ -f "$ICON_SRC" ]] || return 1
  command -v sips >/dev/null 2>&1 && command -v iconutil >/dev/null 2>&1 || return 1

  local iconset="$work/icon.iconset" spec px name
  mkdir -p "$iconset"
  for spec in 16:16x16 32:16x16@2x 32:32x32 64:32x32@2x \
              128:128x128 256:128x128@2x 256:256x256 512:256x256@2x \
              512:512x512 1024:512x512@2x; do
    px="${spec%%:*}"
    name="${spec#*:}"
    sips -s format png -Z "$px" "$ICON_SRC" --out "$iconset/icon_$name.png" >/dev/null 2>&1 || return 1
  done

  iconutil -c icns "$iconset" -o "$dest" >/dev/null 2>&1
}

build_notifier_app() {
  require_macos || return
  command -v osacompile >/dev/null 2>&1 || return 1

  local work
  work="$(mktemp -d)" || return 1

  cat > "$work/notifier.applescript" <<'APPLESCRIPT_EOF'
-- Posts the notification described by each dropped payload file. The file
-- holds one field per line: title, subtitle, message, sound name.

on open theFiles
	repeat with theFile in theFiles
		set thePath to POSIX path of (theFile as alias)
		try
			set payload to (read (theFile as alias) as «class utf8»)
		on error
			set payload to ""
		end try
		do shell script "/bin/rm -f " & quoted form of thePath

		set AppleScript's text item delimiters to linefeed
		set theFields to text items of payload
		set AppleScript's text item delimiters to ""

		set theTitle to my fieldAt(theFields, 1)
		set theSubtitle to my fieldAt(theFields, 2)
		set theMessage to my fieldAt(theFields, 3)
		set theSound to my fieldAt(theFields, 4)

		try
			if theSound is "" then
				display notification theMessage with title theTitle subtitle theSubtitle
			else
				display notification theMessage with title theTitle subtitle theSubtitle sound name theSound
			end if
		on error errMsg number errNum
			my logLine("display notification failed (" & errNum & "): " & errMsg)
		end try
	end repeat
end open

on fieldAt(theFields, theIndex)
	if (count of theFields) < theIndex then return ""
	return item theIndex of theFields
end fieldAt

on logLine(theText)
	try
		do shell script "printf '%s notifier: %s\\n' \"$(date '+%Y-%m-%d %H:%M:%S')\" " & ¬
			quoted form of theText & " >> \"$HOME/Library/Logs/charger-watts.log\""
	end try
end logLine
APPLESCRIPT_EOF

  mkdir -p "$APP_SUPPORT"
  rm -rf "$APP"
  if ! osacompile -o "$APP" "$work/notifier.applescript" >/dev/null 2>&1; then
    rm -rf "$work"
    return 1
  fi

  # The bundle identity is what Notification Center lists and groups by, and
  # LSUIElement keeps the applet out of the Dock while it posts.
  local plist="$APP/Contents/Info.plist"
  plutil -replace CFBundleIdentifier -string "$LABEL" "$plist" >/dev/null 2>&1
  plutil -replace CFBundleName -string "Charger Watts" "$plist" >/dev/null 2>&1
  plutil -replace CFBundleDisplayName -string "Charger Watts" "$plist" >/dev/null 2>&1
  plutil -replace LSUIElement -bool true "$plist" >/dev/null 2>&1

  # osacompile ships its own artwork in an asset catalog, and that wins over
  # CFBundleIconFile — so the stock icons go and ours takes their place.
  if build_icon "$APP/Contents/Resources/charger-watts.icns" "$work"; then
    rm -f "$APP/Contents/Resources/Assets.car" \
          "$APP/Contents/Resources/applet.icns" \
          "$APP/Contents/Resources/droplet.icns"
    plutil -remove CFBundleIconName "$plist" >/dev/null 2>&1
    plutil -replace CFBundleIconFile -string "charger-watts" "$plist" >/dev/null 2>&1
  else
    log "could not build the icon, the notifier keeps the default one"
  fi

  # osacompile signs the bundle; every edit above invalidates that signature,
  # and macOS refuses to launch an app whose seal is broken.
  if ! codesign --force --sign - "$APP" >/dev/null 2>&1; then
    log "could not sign the notifier app"
    rm -rf "$work"
    return 1
  fi

  # Register the bundle so Notification Center picks up the new name and icon
  # straight away instead of serving a cached one.
  local lsregister="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
  [[ -x "$lsregister" ]] && "$lsregister" -f "$APP" >/dev/null 2>&1

  rm -rf "$work"
  [[ -d "$APP" ]]
}

# Compile the applet the first time it is needed, then reuse it.
ensure_notifier_app() {
  [[ -d "$APP" ]] && return 0
  build_notifier_app
}

# ---------------------------------------------------------------------------
# Notifications
# ---------------------------------------------------------------------------

# Escape backslashes and double quotes for embedding in AppleScript.
applescript_escape() {
  printf '%s' "$1" | sed -e 's/\\/\\\\/g' -e 's/"/\\"/g'
}

notify() {
  local title="$1" subtitle="$2" message="$3"

  if ensure_notifier_app; then
    local tmp="${TMPDIR:-/tmp}"
    local payload="${tmp%/}/charger-watts-notify-$$-$(date +%s).txt"
    # One field per line, so a stray newline in an adapter name would shift
    # everything below it.
    printf '%s\n%s\n%s\n%s\n' \
      "${title//$'\n'/ }" "${subtitle//$'\n'/ }" "${message//$'\n'/ }" "${SOUND//$'\n'/}" \
      > "$payload"
    if open -g -a "$APP" "$payload" 2>/dev/null; then
      return
    fi
    rm -f "$payload"
    log "the notifier app would not launch, falling back to osascript"
  fi

  # Last resort: macOS credits these to Script Editor.
  local script
  script="display notification \"$(applescript_escape "$message")\""
  script+=" with title \"$(applescript_escape "$title")\""
  script+=" subtitle \"$(applescript_escape "$subtitle")\""
  [[ -n "$SOUND" ]] && script+=" sound name \"$(applescript_escape "$SOUND")\""
  osascript -e "$script" >/dev/null 2>&1
}

# Build and send the notification for the adapter currently in the globals.
notify_adapter() {
  local title subtitle message

  if [[ "$ADP_WATTS" -gt 0 ]]; then
    title="⚡ ${ADP_WATTS} W"
    # Apple chargers report a Name; third-party ones usually only manage a
    # Description like "pd charger", which still beats saying nothing.
    subtitle="${ADP_NAME:-${ADP_DESC:-$TXT_CONNECTED}}"
  else
    title="⚡ ${TXT_CONNECTED}"
    subtitle="$TXT_UNKNOWN_POWER"
  fi

  # Body: "20,0 V · 4,80 A", falling back to the manufacturer when the
  # adapter does not report voltage and current.
  message=""
  if [[ -n "$ADP_VOLTS" && -n "$ADP_AMPS" ]]; then
    message="${ADP_VOLTS} V · ${ADP_AMPS} A"
  fi
  if [[ -n "$ADP_MFR" && "$ADP_MFR" != "$ADP_NAME" ]]; then
    message="${message:+$message · }${ADP_MFR}"
  fi

  notify "$title" "$subtitle" "$message"
  log "notified: ${title} | ${subtitle} | ${message}"
}

# ---------------------------------------------------------------------------
# Modes
# ---------------------------------------------------------------------------

mode_status() {
  require_macos || return
  read_adapter || { echo "Could not read the IORegistry."; return 1; }

  if [[ "$ADP_CONNECTED" != "yes" ]]; then
    echo "Charger:      not connected"
    return 0
  fi

  settle_adapter
  echo "Charger:      connected"
  echo "Watts:        ${ADP_WATTS:-?} W"
  echo "Voltage:      ${ADP_VOLTS:-?} V"
  echo "Current:      ${ADP_AMPS:-?} A"
  echo "Name:         ${ADP_NAME:-unknown}"
  echo "Manufacturer: ${ADP_MFR:-unknown}"
  echo "Kind:         ${ADP_DESC:-unknown}"
}

mode_build() {
  if build_notifier_app; then
    echo "Notifier app: $APP"
    return 0
  fi
  echo "Could not build the notifier app; notifications will fall back to osascript." >&2
  return 1
}

mode_notify() {
  require_macos || return
  read_adapter || return 1
  if [[ "$ADP_CONNECTED" != "yes" ]]; then
    notify "⚡ ${TXT_CONNECTED}" "$TXT_NO_CHARGER" ""
    echo "$TXT_NO_CHARGER"
    return 0
  fi
  settle_adapter
  notify_adapter
}

mode_watch() {
  require_macos || return
  local last_connected

  # Prime the state so a charger that is already plugged in at login does not
  # fire a notification.
  read_adapter
  last_connected="$ADP_CONNECTED"
  log "watching (adapter currently ${last_connected}, ${ADP_WATTS}W)"

  while IFS= read -r line; do
    # Ignore pmset's own startup banner.
    case "$line" in
      *"logging mode"* | *"IORegisterForSystemPower"*) continue ;;
    esac

    read_adapter || continue

    if [[ "$ADP_CONNECTED" == "yes" && "$last_connected" != "yes" ]]; then
      if settle_adapter; then
        notify_adapter
        last_connected="yes"
      else
        # Unplugged again before PD finished negotiating; stay in the
        # disconnected state so the next connect still notifies.
        log "connect aborted before the adapter reported a wattage"
        last_connected="no"
      fi
    elif [[ "$ADP_CONNECTED" != "yes" && "$last_connected" != "no" ]]; then
      log "disconnected"
      last_connected="no"
    fi
  done < <(pmset -g pslog 2>/dev/null)

  # pmset only exits if something went wrong. Fail so launchd restarts us.
  log "pmset stream ended unexpectedly"
  return 1
}

main() {
  case "${1:-watch}" in
    watch)  mode_watch ;;
    status) mode_status ;;
    notify) mode_notify ;;
    build)  mode_build ;;
    -h | --help | help)
      sed -n '2,15p' "$0" | sed 's/^# \{0,1\}//'
      ;;
    --version | version)
      echo "charger-watts $VERSION"
      ;;
    *)
      echo "Unknown mode: $1" >&2
      echo "Usage: $(basename "$0") [watch|status|notify|build|version]" >&2
      return 64
      ;;
  esac
}

main "$@"
