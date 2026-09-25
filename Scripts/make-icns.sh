#!/bin/sh
# Builds Resources/AppIcon.icns from Scripts/make-icon.swift.
# ICON_STYLE picks the style; see Scripts/make-icon.swift. Default: stripes:scalloped.
set -eu
cd "$(dirname "$0")/.."
style="${ICON_STYLE:-stripes:scalloped}"
tmp="$(mktemp -d)"
set="$tmp/AppIcon.iconset"
mkdir -p "$set"
for size in 16 32 128 256 512; do
  swift Scripts/make-icon.swift "$set/icon_${size}x${size}.png" "$size" "$style" >/dev/null
  double=$((size * 2))
  swift Scripts/make-icon.swift "$set/icon_${size}x${size}@2x.png" "$double" "$style" >/dev/null
done
iconutil -c icns "$set" -o Resources/AppIcon.icns
rm -rf "$tmp"
echo "Built Resources/AppIcon.icns ($style)"
