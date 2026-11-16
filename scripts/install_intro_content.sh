#!/bin/bash
# -----------------------------------------------------------------------------
# Copyright (c) 2026 David B. Foster. All rights reserved.
# Contact: wizeman555@gmail.com
# Unauthorized copying, distribution, modification, or use of this file, in
# whole or in part, is strictly prohibited without the express written
# permission of the copyright holder.
# -----------------------------------------------------------------------------
#
# Put the walkthrough's and the tutorial's pictures on a device (owner,
# 2026-11-14, H4).
#
# Device builds of FLOWS do not carry these pictures inside the app, because
# an app cannot delete files from inside itself. They are delivered here into
# the app's own data folder (Application Support/IntroContent), and FLOWS
# removes them after the walkthrough and the tutorial have been used. Run
# this again, with the device plugged in, to put them back.
#
# Usage:
#   scripts/install_intro_content.sh <device name or id>      a real device
#   scripts/install_intro_content.sh sim <simulator id>       a simulator
#
# FLOWS must already be installed on the target. Needs: Xcode. No Python.
set -euo pipefail

REPO="$(cd "$(dirname "$0")/.." && pwd)"
BUNDLE_ID="com.wizeman555.flows"
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT

mkdir -p "$STAGE/IntroContent"
cp "$REPO"/apple/FLOWS/Resources/WalkthroughArt/wt_*.webp "$STAGE/IntroContent/"
cp "$REPO"/apple/FLOWS/Resources/TutorialArt/tut_*.webp "$STAGE/IntroContent/"
cp "$REPO"/apple/FLOWS/Resources/TutorialArt/tutorial.tsv "$STAGE/IntroContent/"
COUNT=$(ls "$STAGE/IntroContent" | wc -l | tr -d ' ')

if [ "${1:-}" = "sim" ]; then
  SIM="${2:?simulator id}"
  DATA="$(xcrun simctl get_app_container "$SIM" "$BUNDLE_ID" data)"
  DEST="$DATA/Library/Application Support/IntroContent"
  mkdir -p "$DEST"
  cp "$STAGE"/IntroContent/* "$DEST/"
  echo "Put $COUNT files in the simulator's FLOWS data."
else
  DEVICE="${1:?device name or id (or: sim <simulator id>)}"
  xcrun devicectl device copy to --device "$DEVICE" \
    --domain-type appDataContainer --domain-identifier "$BUNDLE_ID" \
    --source "$STAGE/IntroContent" \
    --destination "Library/Application Support/IntroContent" --quiet
  echo "Put $COUNT files in FLOWS on $DEVICE."
fi
echo "Open FLOWS again to see them. The 'removed' note in Settings goes away by itself."
