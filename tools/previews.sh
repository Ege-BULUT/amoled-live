#!/bin/bash
# Makes the small moving pictures of the gallery: t/<id>.avif, three seconds at 8 frames a
# second, 25 KB on average. The apps show these, so nobody downloads a wallpaper to look at it.
# usage: tools/previews.sh <wallpapers> <dist> [folder that keeps finished ones between runs]
# Needs jq and an ffmpeg with SVT-AV1 (FFMPEG=/path/to/ffmpeg) and a built player (AMOLED=/path/to/amoled).
set -euo pipefail
source=$1 dist=$2 kept=${3:-$(mktemp -d)}
amoled=${AMOLED:-$(dirname "$0")/../player/target/release/amoled}
mkdir -p "$kept"
jq -r '.wallpapers[] | "\(.manifest.id) \(.sha256) \(.manifest.poster)"' "$dist/index.json" | while read -r id sha poster; do
  if [ ! -s "$kept/$sha.avif" ]; then
    rm -f "$kept/$id."*
    times=$(jq -nr --argjson t "$poster" '[range(24) | $t + . / 8] | join(",")')
    "$amoled" render "$source/$id" -s 960x540 -t "$times" -o "$kept/$id.png" </dev/null
    # One sheet of 5 x 5 tiles, cut back into its 24 frames.
    SVT_LOG=1 "${FFMPEG:-ffmpeg}" -nostdin -y -loglevel error -framerate 8/25 -i "$kept/$id.png" \
      -vf untile=5x5,scale=480:-2:flags=area -frames:v 24 -c:v libsvtav1 -crf 45 -preset 4 -loop 0 "$kept/$id.avif"
    rm "$kept/$id.png" && mv "$kept/$id.avif" "$kept/$sha.avif"
  fi
  cp "$kept/$sha.avif" "$dist/t/$id.avif"
done
du -ch "$dist"/t/*.avif | tail -1
