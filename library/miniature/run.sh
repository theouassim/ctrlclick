#!/bin/bash
set -euo pipefail
src="$1"
name="$(basename "${src%.*}")"
say() { if [ "$UI_LANG" = fr ]; then echo "$1"; else echo "$2"; fi; }

ffmpeg -nostdin -v error -i "$src" -frames:v 1 -update 1 -q:v 2 "$OUT_DIR/$name.jpg"
