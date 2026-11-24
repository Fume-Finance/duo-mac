#!/bin/bash
# Builds the Duo Mac helper into build/ and (first time only) the launcher app.
#   ./build.sh          build the helper
#   ./build.sh --app    also rebuild /Applications/Duo Mac.app (you'll need to re-allow permissions)
set -euo pipefail
cd "$(dirname "$0")"

echo "▸ Building helper…"
mkdir -p build
if ! swift build -c release --package-path helper > build/swift-build.log 2>&1; then grep -E "error" build/swift-build.log; echo "✗ Build failed"; exit 1; fi
BIN="$(swift build -c release --package-path helper --show-bin-path)/NanoHelper"
[ -x "$BIN" ] || { echo "Build failed"; exit 1; }
# The real binaries live in hidden .bin folders behind symlinks: Spotlight indexes neither, so searching
# "Duo Mac" finds the app and not a bare executable (which opens in Terminal, without the app's permissions).
mkdir -p build/.bin
rm -f "build/Duo Mac"
cp "$BIN" "build/.bin/Duo Mac"
xattr -c "build/.bin/Duo Mac" 2>/dev/null || true
codesign --force --sign - "build/.bin/Duo Mac"
ln -s ".bin/Duo Mac" "build/Duo Mac"

# Built-in Tailscale (helper/tailnet, Go): optional, for a Mac without the Tailscale app.
if command -v go >/dev/null 2>&1; then
  echo "▸ Building built-in Tailscale…"
  # As a small app of its own ("Duo Mac Tailscale.app"), so a VPN's split tunnelling (ExpressVPN
  # lists apps only) can let it bypass the VPN: it's a separate program from the Duo Mac app.
  TSAPP="build/Duo Mac Tailscale.app"
  rm -rf "$TSAPP"; mkdir -p "$TSAPP/Contents/MacOS"
  if (cd helper/tailnet && GOTOOLCHAIN=auto go build -trimpath -o "../../$TSAPP/Contents/MacOS/duo-mac-tailnet" .) > build/tailnet-build.log 2>&1; then
    cat > "$TSAPP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>com.riccardoconti.duomac.tailscale</string>
  <key>CFBundleName</key><string>Duo Mac Tailscale</string>
  <key>CFBundleExecutable</key><string>duo-mac-tailnet</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>LSBackgroundOnly</key><true/>
</dict></plist>
PLIST
    xattr -cr "$TSAPP"; codesign --force --sign - --identifier com.riccardoconti.duomac.tailscale "$TSAPP" 2>/dev/null || true
  else
    echo "  (skipped: see build/tailnet-build.log)"
  fi
fi

if [ ! -f web/icon-mac.png ] || [ ! -d build/AppIcon.iconset ]; then
  echo "▸ Drawing icons…"
  swift tools/make-icons.swift "$PWD"
fi

# Install the helper + web app outside ~/Documents: macOS asks for permission before an app
# may read files in Documents, and would block the helper on that prompt.
INSTALL="$HOME/Library/Application Support/Duo Mac"
# Renamed from MacBook Nano: keep its settings and paired devices.
OLD="$HOME/Library/Application Support/MacBook Nano"
if [ -d "$OLD" ] && [ ! -d "$INSTALL" ]; then
  mv "$OLD" "$INSTALL"
  rm -f "$INSTALL/MacBook Nano"
fi
echo "▸ Installing to $INSTALL"
mkdir -p "$INSTALL/.bin"
cp "build/.bin/Duo Mac" "$INSTALL/.bin/Duo Mac.new"
mv -f "$INSTALL/.bin/Duo Mac.new" "$INSTALL/.bin/Duo Mac"
if [ -x "build/Duo Mac Tailscale.app/Contents/MacOS/duo-mac-tailnet" ]; then
  rm -rf "$INSTALL/Duo Mac Tailscale.app.new"
  cp -R "build/Duo Mac Tailscale.app" "$INSTALL/Duo Mac Tailscale.app.new"
  rm -rf "$INSTALL/Duo Mac Tailscale.app"
  mv "$INSTALL/Duo Mac Tailscale.app.new" "$INSTALL/Duo Mac Tailscale.app"
  rm -f "$INSTALL/.bin/duo-mac-tailnet"   # the old loose copy
fi
[ -L "$INSTALL/Duo Mac" ] || { rm -f "$INSTALL/Duo Mac"; ln -s ".bin/Duo Mac" "$INSTALL/Duo Mac"; }
rsync -a --delete --exclude downloads/ web/ "$INSTALL/web/"
# The Duo Mac Microphone driver: installed into the system by Duo Mac itself (Settings › General),
# which asks for an administrator password.
./tools/make-driver.sh >/dev/null
rsync -a --delete build/DuoMacMicrophone.driver/ "$INSTALL/DuoMacMicrophone.driver/"

APP="/Applications/Duo Mac.app"
# Without admin rights /Applications isn't writable: use ~/Applications (Spotlight lists apps there too).
if [ ! -d "$APP" ] && [ ! -w /Applications ]; then
  APP="$HOME/Applications/Duo Mac.app"
  mkdir -p "$HOME/Applications"
fi
export DUO_MAC_APP="$APP"
# It used to be built in this folder: move it (same signature, so permissions stay).
if [ -d "Duo Mac.app" ] && [ ! -d "$APP" ]; then
  mv "Duo Mac.app" "$APP"
fi
if [ ! -d "$APP" ] || [ "${1:-}" = "--app" ]; then
  ./tools/make-app.sh
fi
echo "✓ Done. Open Duo Mac from Applications (or Spotlight)."
