#!/usr/bin/env bash
# Exporta los SVG del logo a todos los tamaños que usa el sistema.
set -euo pipefail
here="$(cd "$(dirname "$0")/.." && pwd)"
svg="$here/svg"; png="$here/png"
mkdir -p "$png/icons"
for s in 16 22 24 32 48 64 128 256 512; do
  rsvg-convert -w "$s" -h "$s" --keep-aspect-ratio "$svg/fyahos-emblem.svg" -o "$png/icons/fyahos-${s}.png"
done
rsvg-convert -w 1024 "$svg/fyahos-logo-full.svg"        -o "$png/fyahos-logo-1024.png"
rsvg-convert -w 1024 "$svg/fyahos-logo-full-light.svg"  -o "$png/fyahos-logo-light-1024.png"
rsvg-convert -h 256  "$svg/fyahos-flame.svg"            -o "$png/fyahos-flame-256.png"
rsvg-convert -w 600  "$svg/fyahos-wordmark-light.svg"   -o "$png/fyahos-wordmark-light-600.png"
echo "PNG exportados en $png"
