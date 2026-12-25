#!/bin/bash
set -euo pipefail
src="$1"
name="$(basename "${src%.*}")"
say() { if [ "$UI_LANG" = fr ]; then echo "$1"; else echo "$2"; fi; }

ffmpeg -nostdin -v error -i "$src" -map 0:a:0 -c:a libmp3lame -q:a 2 "$OUT_DIR/$name.mp3"
