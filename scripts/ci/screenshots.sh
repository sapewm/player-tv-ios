#!/bin/bash
# Installs the simulator build on one iPhone and one iPad, starts the fake Xtream server and takes the screenshots
# listed in scripts/ci/shots.txt (name|launch arguments|seconds to wait|devices).
# A line named « !sh » runs its second field as a shell command (fake-server modes for the download tests).
# Usage: screenshots.sh <path to PlayerTV.app> <output folder>   (env: IPHONE, IPAD = simulator udids)
set -u
APP="$1"
OUT="$2"
BID=io.github.sapewm.playertv
mkdir -p "$OUT"

if [ -f tools/fake_xtream.py ]; then
  python3 tools/fake_xtream.py 8099 > "$OUT/fake-server.log" 2>&1 &
  SERVER=$!
  BIG=1 python3 tools/fake_xtream.py 8098 > "$OUT/fake-server-big.log" 2>&1 &
  SERVER_BIG=$!
  sleep 4
fi

for dev in iphone ipad; do
  if [ "$dev" = iphone ]; then UDID="${IPHONE:-}"; else UDID="${IPAD:-}"; fi
  [ -z "$UDID" ] && continue
  xcrun simctl boot "$UDID" 2>/dev/null || true
  xcrun simctl bootstatus "$UDID" -b > /dev/null 2>&1
  xcrun simctl status_bar "$UDID" override --time "9:41" --batteryState charged --batteryLevel 100 --wifiBars 3 > /dev/null 2>&1 || true
  xcrun simctl install "$UDID" "$APP"
  # Downloaded .mp4 go to Photos (album « Player TV »): the permission is given as a user would.
  # On the iOS 26 simulator « grant photos » (full access) has no effect (run 47524213273: iOS asked) and
  # « photos-add » gives the « add only » access, which the app uses without asking (no album then).
  xcrun simctl privacy "$UDID" grant photos "$BID" > /dev/null 2>&1 || echo "::warning::$dev : autorisation Photos non accordée"
  xcrun simctl privacy "$UDID" grant photos-add "$BID" > /dev/null 2>&1 || true
  exec 3< scripts/ci/shots.txt
  while IFS='|' read -r -u 3 name args wait devices; do
    case "$name" in ''|'#'*) continue ;; esac
    if [ -n "${devices:-}" ] && [[ "$devices" != *"$dev"* ]]; then continue; fi
    if [ "$name" = "!sh" ]; then
      echo "+ $args"
      bash -c "$args"
      sleep "${wait:-0}"
      continue
    fi
    # shellcheck disable=SC2086
    xcrun simctl launch --terminate-running-process "$UDID" "$BID" $args > /dev/null 2>&1
    sleep "${wait:-5}"
    xcrun simctl io "$UDID" screenshot "$OUT/$dev-$name.png" > /dev/null 2>&1 && echo "shot $dev-$name"
  done
  exec 3<&-
  # v1.4: the same app without a relay address (PTRelayURL emptied in a copy of the .app, as a build whose RELAY_URL
  # is empty): no code, no polling, the screens of v1.3. Then the test build again.
  NR="$(mktemp -d)/PlayerTV.app"
  cp -R "$APP" "$NR"
  plutil -replace PTRelayURL -string "" "$NR/Info.plist"
  if [ -d "$NR/_CodeSignature" ]; then codesign --force --sign - "$NR" > /dev/null 2>&1 || true; fi
  echo "$dev : copie sans relais, PTRelayURL « $(/usr/libexec/PlistBuddy -c 'Print :PTRelayURL' "$NR/Info.plist") »"
  xcrun simctl install "$UDID" "$NR"
  xcrun simctl launch --terminate-running-process "$UDID" "$BID" -PTReset YES -PTLang fr -PTAmbiance night > /dev/null 2>&1
  sleep 6
  xcrun simctl io "$UDID" screenshot "$OUT/$dev-57-sans-relais-connexion.png" > /dev/null 2>&1 && echo "shot $dev-57-sans-relais-connexion"
  xcrun simctl launch --terminate-running-process "$UDID" "$BID" -PTDemoHost http://127.0.0.1:8099 -PTScreen settings -PTLang fr -PTAmbiance night > /dev/null 2>&1
  sleep 6
  xcrun simctl io "$UDID" screenshot "$OUT/$dev-57b-sans-relais-reglages.png" > /dev/null 2>&1 && echo "shot $dev-57b-sans-relais-reglages"
  xcrun simctl install "$UDID" "$APP"
  # Crash journal: two crashes on purpose (Objective-C exception, then Swift fatal error), then a normal start.
  # Each start must log how the previous run ended.
  for kind in exception swift; do
    xcrun simctl launch --terminate-running-process "$UDID" "$BID" -PTCrashTest "$kind" -PTScreen settings -PTLang fr > /dev/null 2>&1
    sleep 11
  done
  xcrun simctl launch --terminate-running-process "$UDID" "$BID" -PTScreen settings -PTLang fr -PTAmbiance night > /dev/null 2>&1
  sleep 6
  xcrun simctl io "$UDID" screenshot "$OUT/$dev-17-apres-plantages.png" > /dev/null 2>&1 && echo "shot $dev-17-apres-plantages"
  # The app's own log (v1.3: with the server, user and password of the local test profile): kept for the CI check.
  DATA=$(xcrun simctl get_app_container "$UDID" "$BID" data 2>/dev/null)
  mkdir -p "$OUT/logs-$dev"
  for dir in "$DATA/Documents/Journal" "$DATA/Library/Caches/Logs"; do
    if [ -n "$DATA" ] && [ -d "$dir" ]; then cp "$dir"/* "$OUT/logs-$dev/" 2>/dev/null || true; fi
  done
  echo "--- $dev : fins d'exécution et plantages relevés par le journal"
  grep -h -E "\[Historique\]|\[PLANTAGE\]|\[Test\]" "$OUT/logs-$dev/"*.log 2>/dev/null | tail -12 || true
  if ! grep -q "PLANTAGE (exception" "$OUT/logs-$dev/"*.log 2>/dev/null || ! grep -q "PLANTAGE (signal SIGTRAP" "$OUT/logs-$dev/"*.log 2>/dev/null; then
    echo "::warning::$dev : le journal ne montre pas les deux plantages de test"
  fi
  xcrun simctl shutdown "$UDID" > /dev/null 2>&1 || true
done

[ -n "${SERVER:-}" ] && kill "$SERVER" 2>/dev/null
[ -n "${SERVER_BIG:-}" ] && kill "$SERVER_BIG" 2>/dev/null
exit 0
