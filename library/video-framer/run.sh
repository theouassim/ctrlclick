#!/bin/bash
set -euo pipefail
src="$1"
name="$(basename "${src%.*}")"
say() { if [ "$UI_LANG" = fr ]; then echo "$1"; else echo "$2"; fi; }

max=50000000
out="$OUT_DIR/$name-framer.mp4"
before="$(stat -f %z "$src")"
# 1920 px au plus sur le grand côté, sans jamais agrandir.
size="scale='if(gte(iw,ih),min(1920,iw),-2)':'if(gte(iw,ih),-2,min(1920,ih))',scale=trunc(iw/2)*2:trunc(ih/2)*2"

# On vise une qualité. Le poids n'est qu'un plafond.
ffmpeg -nostdin -v error -i "$src" -map 0:v:0 -map "0:a:0?" -vf "$size" \
  -c:v libx264 -preset medium -crf 25 -pix_fmt yuv420p -c:a aac -b:a 128k -movflags +faststart "$out"

if [ "$(stat -f %z "$out")" -gt "$max" ]; then
  seconds="$(ffprobe -v error -show_entries format=duration -of csv=p=0 "$src")"
  rate="$(awk -v d="$seconds" 'BEGIN { printf "%d", 47000000 * 8 / d / 1000 - 128 }')"
  if [ "$rate" -lt 150 ]; then
    rm -f "$out"
    say "Trop longue pour tenir sous 50 Mo en restant regardable." "Too long to fit under 50 MB and stay watchable."
    exit 0
  fi
  for pass in 1 2; do
    if [ "$pass" = 1 ]; then target=(-an -f null /dev/null); else target=(-c:a aac -b:a 128k -movflags +faststart "$out"); fi
    ffmpeg -nostdin -v error -y -i "$src" -map 0:v:0 -map "0:a:0?" -vf "$size" -c:v libx264 -preset medium \
      -b:v "${rate}k" -pix_fmt yuv420p -pass "$pass" -passlogfile "$TMPDIR/pass" "${target[@]}"
  done
fi

if [ "$(stat -f %z "$out")" -ge "$before" ]; then
  rm -f "$out"
  say "Déjà plus légère que la version compressée. Rien à changer." "Already lighter than the compressed version. Nothing to change."
fi
