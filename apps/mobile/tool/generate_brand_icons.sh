#!/usr/bin/env bash
# Rebuild launcher icons and favicons from the hero's shared brand mark.
set -euo pipefail
cd "$(dirname "$0")/.."
magick -density 384 -background none assets/branding/music_room_logo.svg -resize 1024x1024 PNG32:assets/music_room_logo.png

make_icon() {
  local size=$1 mark_size=$2 target=$3 background=$4
  magick -size "${size}x${size}" "xc:${background}" \
    \( assets/music_room_logo.png -resize "${mark_size}x${mark_size}" \) \
    -gravity center -compose over -composite "PNG32:${target}"
}

make_icon 32 30 web/favicon.png none
for size in 192 512; do
  make_icon "$size" "$((size * 80 / 100))" "web/icons/Icon-${size}.png" '#101012'
  make_icon "$size" "$((size * 60 / 100))" "web/icons/Icon-maskable-${size}.png" '#101012'
done

for spec in mdpi:48 hdpi:72 xhdpi:96 xxhdpi:144 xxxhdpi:192; do
  density=${spec%:*}
  size=${spec#*:}
  directory="android/app/src/main/res/mipmap-${density}"
  make_icon "$size" "$((size * 80 / 100))" "$directory/ic_launcher.png" '#101012'
  # Keep the complete mark inside Android's adaptive icon safe zone.
  foreground_size=$((size * 108 / 48))
  make_icon "$foreground_size" "$((foreground_size * 60 / 100))" "$directory/ic_launcher_foreground.png" none
done
