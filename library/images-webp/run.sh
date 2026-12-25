#!/bin/bash
set -euo pipefail
src="$1"
name="$(basename "${src%.*}")"
say() { if [ "$UI_LANG" = fr ]; then echo "$1"; else echo "$2"; fi; }

# sips lit tous les formats du Mac (HEIC compris) et ramène les couleurs en sRGB.
srgb="/System/Library/ColorSync/Profiles/sRGB Profile.icc"
png="$TMPDIR/image.png"
sips -s format png --matchTo "$srgb" "$src" --out "$png" >/dev/null

# Remet la photo dans le bon sens : l'indication de rotation se perd en WebP.
case "$ORIENTATION" in 2|5|7) sips -f horizontal "$png" >/dev/null ;; 4) sips -f vertical "$png" >/dev/null ;; esac
case "$ORIENTATION" in 3) turn=180 ;; 6|7) turn=90 ;; 5|8) turn=270 ;; *) turn=0 ;; esac
if [ "$turn" != 0 ]; then sips -r "$turn" "$png" >/dev/null; fi

width="$(sips -g pixelWidth "$png" | awk '/pixelWidth/ { print $2 }')"
resize=()
if [ "$width" -gt 2400 ]; then resize=(-resize 2400 0); fi
cwebp -quiet -q 82 ${resize[@]+"${resize[@]}"} "$png" -o "$OUT_DIR/$name.webp"
