#!/bin/zsh
# Builds SiriMote Amp.app into ./build (or $OUT, e.g. OUT=build-next ./build.sh to build a new
# copy without disturbing a running ./build/SiriMoteAmp.app).
# WITH_BROADLINK=1 ./build.sh also installs the optional Broadlink IR blaster helper.
set -euo pipefail
cd "$(dirname "$0")"

swift build -c release
APP=${OUT:-build}/SiriMoteAmp.app
mkdir -p "$(dirname "$APP")"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/SiriMoteAmp "$APP/Contents/MacOS/SiriMoteAmp"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>local.sirimote-amp</string>
  <key>CFBundleName</key><string>SiriMote Amp</string>
  <key>CFBundleExecutable</key><string>SiriMoteAmp</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.1</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSUIElement</key><true/>
  <key>NSLocalNetworkUsageDescription</key><string>Sends the remote's volume and mute buttons to the amplifier through your Harmony Hub.</string>
  <key>NSAppTransportSecurity</key><dict><key>NSAllowsLocalNetworking</key><true/></dict>
  <key>NSAppleEventsUsageDescription</key><string>Shows the Restart / Sleep / Shut Down dialog when you press the remote's power button.</string>
</dict></plist>
PLIST
codesign --force --sign - "$APP"

if [[ "${WITH_BROADLINK:-0}" == 1 ]]; then
# Broadlink helper in its own Python environment
SUPPORT="$HOME/Library/Application Support/SiriMoteAmp"
mkdir -p "$SUPPORT"
cp tools/broadlink_ir.py "$SUPPORT/"
if [[ ! -x "$SUPPORT/venv/bin/python" ]]; then
  /usr/bin/python3 -m venv "$SUPPORT/venv"
fi
"$SUPPORT/venv/bin/pip" install --quiet --upgrade broadlink
fi

echo "Built $APP"
