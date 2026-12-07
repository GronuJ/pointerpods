#!/usr/bin/env bash
# Builds build/PointerPods.app. With --install, also copies it to ~/Applications.
set -euo pipefail
cd "$(dirname "$0")"

swift_cmd=(swift build -c release --product PointerPods)
if ! swift build -c release --product PointerPods; then
    # Some environments (CI, hardened sandboxes) block SwiftPM's own sandbox.
    swift_cmd+=(--disable-sandbox)
    "${swift_cmd[@]}"
fi
bin="$("${swift_cmd[@]}" --show-bin-path)/PointerPods"

app=build/PointerPods.app
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp -f "$bin" "$app/Contents/MacOS/PointerPods"
cp -f Resources/Info.plist "$app/Contents/Info.plist"
cp -f Resources/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
# Ad-hoc signature. macOS only shows the Motion permission prompt to a signed app bundle.
codesign --force --sign - --identifier dev.pointerpods.PointerPods "$app"
echo "Built $app"

if [[ "${1:-}" == "--install" ]]; then
    mkdir -p "$HOME/Applications"
    ditto "$app" "$HOME/Applications/PointerPods.app"
    echo "Installed to ~/Applications/PointerPods.app"
fi
