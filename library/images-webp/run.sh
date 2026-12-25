#!/bin/bash
set -euo pipefail
src="$1"
name="$(basename "${src%.*}")"
say() { if [ "$UI_LANG" = fr ]; then echo "$1"; else echo "$2"; fi; }

# sips lit tous les formats du Mac (HEIC compris) et ramène les couleurs en sRGB.
srgb="/System/Library/ColorSync/Profiles/sRGB Profile.icc"
png="$TMPDIR/image.png"
sips -s format png --matchTo "$srgb" "$src" --out "$png" >/dev/null
width="$(sips -g pixelWidth "$png" | awk '/pixelWidth/ { print $2 }')"
resize=()
if [ "$width" -gt 2400 ]; then resize=(-resize 2400 0); fi
cwebp -quiet -q 82 ${resize[@]+"${resize[@]}"} "$png" -o "$OUT_DIR/$name.webp"
