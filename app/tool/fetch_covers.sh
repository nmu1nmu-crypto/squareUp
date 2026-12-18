#!/usr/bin/env bash
# Downloads the default group cover photos listed in tool/covers.tsv into
# assets/covers/<kind>.jpg (1200px wide, ~80% JPEG). Run from app/.
# Needs network access to unsplash.com and images.unsplash.com, plus
# ImageMagick (`convert`) for the final resize.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p assets/covers
grep -v '^#' tool/covers.tsv | while IFS=$'\t' read -r kind id _ _; do
  [ -n "$kind" ] && [ "$id" != "-" ] || continue
  out="assets/covers/$kind.jpg"
  echo "Fetching $kind ($id)"
  curl -fsSL --retry 3 -o "$out.tmp" \
    "https://unsplash.com/photos/$id/download?force=true&w=1600"
  convert "$out.tmp" -auto-orient -resize '1200x1200>' -strip \
    -sampling-factor 4:2:0 -quality 80 -interlace JPEG "$out"
  rm "$out.tmp"
done
ls -l assets/covers
