#!/usr/bin/env bash
# Build Windows shell sizes from Axiom's vector sources, without platform effects.
set -euo pipefail
cd "$(dirname "$0")"
source_dir=../../../Sources/AxiomApp/AppIcon.icon/Assets
work=$(mktemp -d)
{
  cat <<'SVG'
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024">
<defs><linearGradient id="surface" x1=".16" x2=".75" y1="0" y2="1">
<stop stop-color="#0087DA"/><stop offset=".6" stop-color="#164AB1"/><stop offset="1" stop-color="#28367D"/>
</linearGradient></defs>
<rect x="32" y="32" width="960" height="960" rx="195" fill="url(#surface)"/>
SVG
  for mark in Parabola Secant Intersection; do
    sed '1d;$d' "$source_dir/$mark.svg"
  done
  echo '</svg>'
} > "$work/icon.svg"
for size in 16 20 24 32 40 48 64 96 128 256; do
  inkscape "$work/icon.svg" -w "$size" -h "$size" --export-filename="$work/$size.png"
done
cp "$work/256.png" Axiom.png
magick "$work"/{16,20,24,32,40,48,64,96,128,256}.png Axiom.ico
