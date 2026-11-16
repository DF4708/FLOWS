#!/bin/bash
# -----------------------------------------------------------------------------
# Copyright (c) 2026 David B. Foster. All rights reserved.
# Contact: wizeman555@gmail.com
# Unauthorized copying, distribution, modification, or use of this file, in
# whole or in part, is strictly prohibited without the express written
# permission of the copyright holder.
# -----------------------------------------------------------------------------
# Hand the demo keys to the development copy of FLOWS.
#
#   ./scripts/install_demo_keys.sh           the Mac app
#   ./scripts/install_demo_keys.sh sim       the booted iPhone simulator
#   ./scripts/install_demo_keys.sh device    the connected iPhone
#
# The keys live in apple/FLOWS/Local/demo-keys.json, which git ignores:
#
#   { "googlePlaces.key": "...", "yelp.key": "...", "tomtom.key": "..." }
#
# This copies that file into the app's own folder. The next launch of a
# Debug build moves the keys into the Keychain and deletes the copy
# (apple/FLOWS/Sources/Core/DemoKeys.swift). Nothing here prints a key, and
# no key is ever part of a build or a commit.
set -euo pipefail

REPO="$(cd "$(dirname "$0")/.." && pwd)"
KEYS="$REPO/apple/FLOWS/Local/demo-keys.json"
NAME="demo-keys.json"
IOS_ID="com.wizeman555.flows"
MAC_ID="com.flows.app.mac"

if [ ! -f "$KEYS" ]; then
  echo "No keys file at apple/FLOWS/Local/demo-keys.json." >&2
  exit 1
fi

case "${1:-mac}" in
  mac)
    DEST="$HOME/Library/Containers/$MAC_ID/Data/Library/Application Support"
    if [ ! -d "$DEST" ]; then
      echo "Open FLOWS on this Mac once first, then run this again." >&2
      exit 1
    fi
    install -m 600 "$KEYS" "$DEST/$NAME"
    ;;
  sim)
    DATA="$(xcrun simctl get_app_container booted "$IOS_ID" data)"
    mkdir -p "$DATA/Library/Application Support"
    install -m 600 "$KEYS" "$DATA/Library/Application Support/$NAME"
    ;;
  device)
    DEVICE="${FLOWS_DEVICE:-}"
    if [ -z "$DEVICE" ]; then
      echo "Set FLOWS_DEVICE to the iPhone's name or identifier (xcrun devicectl list devices)." >&2
      exit 1
    fi
    xcrun devicectl device copy to --device "$DEVICE" \
      --domain-type appDataContainer --domain-identifier "$IOS_ID" \
      --source "$KEYS" --destination "Library/Application Support/$NAME" >/dev/null
    ;;
  *)
    echo "Say mac, sim or device." >&2
    exit 1
    ;;
esac

echo "Copied. Open the Debug build of FLOWS once to move the keys into the Keychain."
