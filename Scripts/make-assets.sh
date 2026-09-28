#!/bin/sh
# Builds Resources/Assets.car with an AppIcon set from Scripts/make-icon.swift.
# ICON_STYLE picks the style; see Scripts/make-icon.swift. Default: stripes:scalloped.
set -eu
cd "$(dirname "$0")/.."
style="${ICON_STYLE:-stripes:scalloped}"
tmp="$(mktemp -d)"
set="$tmp/AppIcon.xcassets/AppIcon.appiconset"
mkdir -p "$set"
entries=""
for size in 16 32 128 256 512; do
  for scale in 1 2; do
    px=$((size * scale))
    file="icon_${size}x${size}@${scale}x.png"
    swift Scripts/make-icon.swift "$set/$file" "$px" "$style" >/dev/null
    entries="$entries{\"filename\":\"$file\",\"idiom\":\"mac\",\"scale\":\"${scale}x\",\"size\":\"${size}x${size}\"},"
  done
done
entries="${entries%,}"
printf '{"images":[%s],"info":{"author":"xcode","version":1}}\n' "$entries" > "$set/Contents.json"
mkdir -p "$tmp/out"
xcrun actool "$tmp/AppIcon.xcassets" --compile "$tmp/out" --platform macosx --minimum-deployment-target 15.0 \
  --app-icon AppIcon --output-partial-info-plist "$tmp/out/partial.plist" >/dev/null
cp "$tmp/out/Assets.car" Resources/Assets.car
rm -rf "$tmp"
echo "Built Resources/Assets.car ($style)"
