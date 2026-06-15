#!/usr/bin/env bash
# Merge Osmo Action 6 MP4 clips (HEVC/H.265) from the current directory.
set -euo pipefail

OUTPUT="merged.mp4"
CODEC="hevc"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

command -v ffmpeg >/dev/null || { echo "Need ffmpeg: brew install ffmpeg" >&2; exit 1; }
command -v ffprobe >/dev/null || { echo "Need ffprobe: brew install ffmpeg" >&2; exit 1; }

files=()
for f in *; do
  [[ -f "$f" && "$f" != "$OUTPUT" ]] || continue
  [[ "$(echo "$f" | tr '[:upper:]' '[:lower:]')" == *.mp4 ]] || continue

  codec=$(ffprobe -v error -select_streams v:0 \
    -show_entries stream=codec_name \
    -of default=noprint_wrappers=1:nokey=1 "$f")

  echo $f $codec
  if [[ "$codec" == "$CODEC" ]]; then
    files+=("$f")
  else 
    echo "Warning: skip $f uses $codec, expected $CODEC (Osmo Action 6 H.265)" >&2
  fi
done
[[ ${#files[@]} -gt 0 ]] || { echo "No .mp4 files here." >&2; exit 1; }


sorted=$(printf '%s\n' "${files[@]}" | sort -V)
files=()
while IFS= read -r line; do
  [[ -n "$line" ]] && files+=("$line")
done <<<"$sorted"

echo "Merging ${#files[@]} clips → $OUTPUT"

i=0
list="$TMP/list.txt"
: >"$list"
echo Prepare list.txt: $list


for f in "${files[@]}"; do
  rotation=$(ffprobe -v error -select_streams v:0 \
    -show_entries stream_side_data=rotation:stream_tags=rotate \
    -of default=noprint_wrappers=1:nokey=1 "$f" 2>/dev/null | head -1)
  rotation=${rotation%%.*}
  rotation=${rotation:-0}

  if [[ "$rotation" != "0" ]]; then
    echo "Info: $f has rotation $rotation, will be fixed during merge." >&2

    rotated="$TMP/norm_$f"
    ffmpeg -y -i "$f" \
      -c:v h264_videotoolbox -b:v 40M \
      -c:a copy \
      -movflags +faststart \
      "$rotated"

    echo rotated $rotated >&2

    echo "file '$rotated'" >> "$list"
  else
    echo "file '$f'" >> "$list"
    echo "Info: $f has no rotation, should merge without re-encoding." >&2
  fi
done

cat $list

ffmpeg -loglevel error -stats -f concat -safe 0 -i "$list" -c copy "$OUTPUT"
