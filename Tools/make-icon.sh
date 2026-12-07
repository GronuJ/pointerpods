#!/usr/bin/env bash
# Regenerates Resources/AppIcon.icns from Tools/make-icon.swift.
# Needs Xcode command line tools (swift, sips, iconutil).
set -euo pipefail
cd "$(dirname "$0")/.."

mkdir -p Resources/AppIcon.iconset
swift Tools/make-icon.swift

# The master is icon_512x512@2x.png; derive the other sizes from it, then build the .icns.
cd Resources/AppIcon.iconset
for size in 16 32 128 256 512; do
    sips -z "$size" "$size" icon_512x512@2x.png --out "icon_${size}x${size}.png" >/dev/null
    double=$((size * 2))
    sips -z "$double" "$double" icon_512x512@2x.png --out "icon_${size}x${size}@2x.png" >/dev/null
done
cd ..
iconutil -c icns AppIcon.iconset -o AppIcon.icns
echo "Wrote Resources/AppIcon.icns"
