#!/bin/bash
# -----------------------------------------------------------------------------
# Copyright (c) 2026 David B. Foster. All rights reserved.
# Contact: wizeman555@gmail.com
# Unauthorized copying, distribution, modification, or use of this file, in
# whole or in part, is strictly prohibited without the express written
# permission of the copyright holder.
# -----------------------------------------------------------------------------
#
# Build apple/FLOWS/Resources/nwr_transmitters.tsv: every NOAA Weather Radio
# transmitter with its dial number and position, so the Radio card can say
# which frequency to tune by hand at the driver's GPS position (owner,
# 2026-11-14, D7).
#
# SOURCE: https://www.weather.gov/source/nwr/JS/CCL.js (the list behind
# weather.gov/nwr). A work of the United States Government: public domain,
# free for commercial use with nothing owed.
#
# The source has one row per county served; this keeps one row per
# transmitter. Columns: call sign, MHz, latitude, longitude, watts, state,
# site name. The "out of service" mark is left out on purpose: it changes
# daily and a shipped table would be wrong about it.
#
# Usage: scripts/fetch_nwr_transmitters.sh
# Needs: curl, awk, sort. No Python — FLOWS has none.
set -euo pipefail

REPO="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$REPO/apple/FLOWS/Resources/nwr_transmitters.tsv"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

curl -sS -L --fail --max-time 120 -A "Mozilla/5.0" -o "$WORK/ccl.js" \
  "https://www.weather.gov/source/nwr/JS/CCL.js"

awk '
function val(s,   a) { a = s; sub(/^[^"]*"/, "", a); sub(/";[ \r]*$/, "", a); gsub(/\t/, " ", a); return a }
/^SITENAME\[/ { name = val($0) }
/^SITESTATE\[/ { st = val($0) }
/^FREQ\[/ { f = val($0) }
/^CALLSIGN\[/ { c = val($0) }
/^LAT\[/ { la = val($0) }
/^LON\[/ { lo = val($0) }
/^PWR\[/ { p = val($0) }
/^REMARKS\[/ {
  # A row is kept once per call sign, and only when it can be tuned and placed.
  if (c != "" && !(c in seen) && f ~ /^162\.[0-9]+$/ && la + 0 != 0 && lo + 0 != 0) {
    seen[c] = 1
    print c "\t" f "\t" la "\t" lo "\t" p "\t" st "\t" name
  }
}
' "$WORK/ccl.js" | LC_ALL=C sort > "$WORK/t.tsv"

ROWS=$(wc -l < "$WORK/t.tsv" | tr -d ' ')
# Last known good: a short or empty answer never replaces the shipped table.
if [ "$ROWS" -lt 900 ]; then
  echo "only $ROWS transmitters read; keeping the shipped table" >&2
  exit 1
fi
mv "$WORK/t.tsv" "$OUT"
echo "nwr_transmitters.tsv: $ROWS transmitters"
