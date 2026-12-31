#!/bin/zsh
# Renders Design/AppIcon*.svg into the asset catalog. Requires rsvg-convert (brew install librsvg)
# and magick (brew install imagemagick).
set -euo pipefail
cd "${0:A:h}/.."
out=App/Assets.xcassets/AppIcon.appiconset
for size in 16 32 64 128 256 512 1024; do
  source=Design/AppIcon.svg
  (( size <= 32 )) && source=Design/AppIcon-small.svg
  rsvg-convert -w $size -h $size "$source" -o "$out/icon_$size.png"
done
# iPhone and iPad cut the corners themselves: the same drawing up to the edges and without transparency.
sed -e 's/viewBox="0 0 1024 1024"/viewBox="100 100 824 824"/' -e 's/rx="185"/rx="0"/g' Design/AppIcon.svg \
  | rsvg-convert -w 1024 -h 1024 | magick - -background '#120D4A' -alpha remove -alpha off "$out/icon_ios.png"
echo "Updated $out"
