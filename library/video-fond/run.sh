#!/bin/bash
set -euo pipefail
src="$1"
name="$(basename "${src%.*}")"
say() { if [ "$UI_LANG" = fr ]; then echo "$1"; else echo "$2"; fi; }

size="scale='if(gte(iw,ih),min(1920,iw),-2)':'if(gte(iw,ih),-2,min(1920,ih))',scale=trunc(iw/2)*2:trunc(ih/2)*2"
ffmpeg -nostdin -v error -i "$src" -map 0:v:0 -an -vf "$size,fps='min(30,source_fps)'" \
  -c:v libx264 -preset slow -crf 29 -pix_fmt yuv420p -movflags +faststart "$OUT_DIR/$name-fond.mp4"
ffmpeg -nostdin -v error -i "$src" -frames:v 1 -update 1 -vf "$size" -q:v 4 "$OUT_DIR/$name-fond.jpg"
