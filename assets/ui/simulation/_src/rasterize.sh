#!/bin/sh
# SVG -> PNG. Console art is authored at 1920x1080 px (1x) with a 2x copy.
# Panorama glyphs are authored at 1 unit = 0.02 deg; at 3840x2160 with the 68 deg
# vertical FOV (chase_camera.gd base_fov) 1 deg ~= 27.9 px, so 1x = 55.8%, 2x = 111.6%.
cd "$(dirname "$0")/.." || exit 1
for f in palette.svg console/*.svg console/keys/*.svg console/list/*.svg; do
  magick -background none -density 96 "$f" "${f%.svg}.png"
  magick -background none -density 192 "$f" "${f%.svg}@2x.png"
done
for f in panorama/*.svg panorama/*/*.svg; do
  magick -background none -density 96 "$f" -resize 55.8% "${f%.svg}.png"
  magick -background none -density 96 "$f" -resize 111.6% "${f%.svg}@2x.png"
done
# Screen-space HUD (third-person / panorama overlay): authored in 3840x2160 px, so 1x = 100%.
for f in hud/*.svg hud/*/*.svg; do
  magick -background none -density 96 "$f" "${f%.svg}.png"
  magick -background none -density 192 "$f" "${f%.svg}@2x.png"
done
