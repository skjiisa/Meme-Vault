#!/bin/zsh
# Seeds simulators with the App Store screenshot photo set.
#
# Usage: Tools/ScreenshotSeed/seed_sim.sh <path to Debug "Meme Vault.app"> <udid>...
#
# For each simulator: wipes its photo library (dropping the stock photos, which
# can't be removed from the app without a system prompt), installs the app,
# grants Photos access, runs the DEBUG ScreenshotSeeder (which imports the
# photos into albums and exits), marks onboarding done, and sets a clean
# 9:41 status bar. Downloads the photos first if they're missing.
set -euo pipefail
SEED=${0:A:h}
APP=$1; shift
BID=app.lyons.Meme-Vault

python3 "$SEED/download.py"

for U in "$@"; do
  echo "== $U"
  xcrun simctl shutdown $U 2>/dev/null || true
  rm -rf ~/Library/Developer/CoreSimulator/Devices/$U/data/Media/{DCIM,PhotoData}
  xcrun simctl boot $U
  xcrun simctl bootstatus $U -b >/dev/null
  xcrun simctl install $U "$APP"
  xcrun simctl privacy $U grant photos $BID
  C=$(xcrun simctl get_app_container $U $BID data)
  rm -rf "$C/tmp/seed"; mkdir -p "$C/tmp/seed"
  cp -R "$SEED/photos" "$SEED/seed.json" "$C/tmp/seed/"
  SIMCTL_CHILD_MV_SEED_MANIFEST="$C/tmp/seed/seed.json" \
    xcrun simctl launch --console-pty --terminate-running-process $U $BID 2>&1 \
    | grep -E "ScreenshotSeeder: (warning|done|failed)" || true
  rm -rf "$C/tmp/seed"
  PREFS="$C/Library/Preferences/$BID.plist"
  xcrun simctl spawn $U defaults write "$PREFS" hasOnboarded -bool YES
  xcrun simctl spawn $U defaults write "$PREFS" hasSeenSortTip -bool YES
  xcrun simctl status_bar $U override --time "9:41" --batteryState discharging \
    --batteryLevel 100 --cellularBars 4 --wifiBars 3 || true
done
