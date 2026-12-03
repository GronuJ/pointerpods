#!/usr/bin/env bash
# Builds build/PointerPods.app. With --install, also copies it to ~/Applications.
set -euo pipefail
cd "$(dirname "$0")"

swift build -c release --product PointerPods
bin="$(swift build -c release --show-bin-path)/PointerPods"

app=build/PointerPods.app
mkdir -p "$app/Contents/MacOS"
cp -f "$bin" "$app/Contents/MacOS/PointerPods"
cp -f Resources/Info.plist "$app/Contents/Info.plist"
# Ad-hoc signature. macOS only shows the Motion permission prompt to a signed app bundle.
codesign --force --sign - --identifier dev.pointerpods.PointerPods "$app"
echo "Built $app"

if [[ "${1:-}" == "--install" ]]; then
    mkdir -p "$HOME/Applications"
    ditto "$app" "$HOME/Applications/PointerPods.app"
    echo "Installed to ~/Applications/PointerPods.app"
fi
