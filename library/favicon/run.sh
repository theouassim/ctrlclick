#!/bin/bash
set -euo pipefail
src="$1"
name="$(basename "${src%.*}")"
say() { if [ "$UI_LANG" = fr ]; then echo "$1"; else echo "$2"; fi; }

for size in 16 32 48 180 192 512; do
  sips -s format png -Z "$size" --padToHeightWidth "$size" "$size" "$src" --out "$OUT_DIR/$name-$size.png" >/dev/null
done
