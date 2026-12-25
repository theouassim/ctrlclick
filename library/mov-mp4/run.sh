#!/bin/bash
set -euo pipefail
src="$1"
name="$(basename "${src%.*}")"
say() { if [ "$UI_LANG" = fr ]; then echo "$1"; else echo "$2"; fi; }

# Déjà en H.264 : on change seulement l'emballage, sans perte et en un instant.
codec="$(ffprobe -v error -select_streams v:0 -show_entries stream=codec_name,pix_fmt -of csv=p=0 "$src")"
if [ "$codec" = "h264,yuv420p" ]; then
  video=(-c:v copy)
else
  video=(-c:v libx264 -preset medium -crf 20 -pix_fmt yuv420p -vf "scale=trunc(iw/2)*2:trunc(ih/2)*2")
fi
ffmpeg -nostdin -v error -i "$src" -map 0:v:0 -map "0:a:0?" "${video[@]}" \
  -c:a aac -b:a 192k -movflags +faststart "$OUT_DIR/$name.mp4"
