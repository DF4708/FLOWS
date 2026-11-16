#!/bin/zsh
# -----------------------------------------------------------------------------
# Copyright (c) 2026 David B. Foster. All rights reserved.
# Contact: wizeman555@gmail.com
# Unauthorized copying, distribution, modification, or use of this file, in
# whole or in part, is strictly prohibited without the express written
# permission of the copyright holder.
# -----------------------------------------------------------------------------
#
# Builds the walkthrough pictures the app ships from the owner's painted
# pictures: cuts each one out of its pink ground and packs it as WebP.
#
#   scripts/build_walkthrough_art.sh <folder with pic-01.webp ... pic-17.webp>
#
# Needs swiftc (Xcode), cwebp (brew install webp) and ffmpeg (brew install ffmpeg).
set -euo pipefail

SRC="${1:?usage: build_walkthrough_art.sh <folder with the pictures>}"
ROOT="${0:A:h:h}"
OUT="$ROOT/apple/FLOWS/Resources/WalkthroughArt"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
CWEBP="$(command -v cwebp || echo /opt/homebrew/bin/cwebp)"

swiftc -O "$ROOT/scripts/cut_walkthrough_art.swift" -o "$WORK/cut"
C="$WORK/cut"
mkdir -p "$OUT" "$WORK/png"
P="$WORK/png"

# Backgrounds. The garage and the bedroom have their window glass cut out,
# so the sky drawn behind them shows through.
"$C" "$SRC/pic-17.webp" "$P/wt_coast.png" --nokey
"$C" "$SRC/pic-12.webp" "$P/wt_beach.png" --nokey
"$C" "$SRC/pic-09.webp" "$P/wt_garage.png" --pad 0
"$C" "$SRC/pic-05.webp" "$P/wt_bedroom.png" --pad 0

# The sky between the trees at the coast's left edge, for the daytime tint:
# pink, purple and orange count as sky; green, bark and the far ridge do not.
ffmpeg -loglevel error -y -i "$P/wt_coast.png" -vf "crop=300:140:0:0,format=rgba,geq=r=255:g=255:b=255:a='255*lt(g(X,Y),(0.75+0.13*gt(r(X,Y),235))*r(X,Y))*gt(b(X,Y)+255*gt(r(X,Y),235),90)'" "$P/wt_coast_sky.png"

# Cut-outs.
"$C" "$SRC/pic-15.webp" "$P/wt_car.png" --width 1000
"$C" "$SRC/pic-14.webp" "$P/wt_wheel.png" --width 128
# The two ball throwers reach across each other, so the sheet is cut in two
# between them first.
"$C" "$SRC/pic-13.webp" "$P/wt_peopleA.png" --crop 0,0,662,667 --cells 8 --scale 0.5
"$C" "$SRC/pic-13.webp" "$P/wt_peopleB.png" --crop 662,0,1338,667 --cells 8 --scale 0.5
"$C" "$SRC/pic-11.webp" "$P/wt_couple.png" --width 640
"$C" "$SRC/pic-10.webp" "$P/wt_radio.png" --width 220
"$C" "$SRC/pic-08.webp" "$P/wt_creeper.png" --cells 60 --scale 0.5
"$C" "$SRC/pic-07.webp" "$P/wt_sweeper.png" --cells 60 --scale 0.5
"$C" "$SRC/pic-06.webp" "$P/wt_label.png" --cells 30
"$C" "$SRC/pic-04.webp" "$P/wt_sleeper.png" --width 480
"$C" "$SRC/pic-03.webp" "$P/wt_typist.png" --width 420
"$C" "$SRC/pic-02.webp" "$P/wt_cat.png" --cells 20 --scale 0.5

rm -f "$OUT"/wt_*.webp(N)
for f in "$P"/wt_*.png; do
    name="${f:t:r}"
    case "$name" in
        wt_coast | wt_beach | wt_garage | wt_bedroom) q=82 ;;
        *) q=90 ;;
    esac
    "$CWEBP" -quiet -q "$q" -alpha_q 100 -m 6 "$f" -o "$OUT/$name.webp"
done
ls -l "$OUT" | awk '{ n += $5 } END { print "walkthrough art:", n, "bytes" }'
