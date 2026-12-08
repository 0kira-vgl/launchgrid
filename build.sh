#!/bin/sh
# Builds build/LaunchGrid.app and installs it to /Applications
set -e
cd "$(dirname "$0")"
APP="build/LaunchGrid.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
swiftc -O -o "$APP/Contents/MacOS/LaunchGrid" Sources/*.swift -framework Cocoa -framework SwiftUI -framework ServiceManagement
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>LaunchGrid</string>
  <key>CFBundleIdentifier</key><string>com.matheus.launchgrid</string>
  <key>CFBundleExecutable</key><string>LaunchGrid</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleDevelopmentRegion</key><string>pt-BR</string>
  <key>CFBundleLocalizations</key><array><string>pt-BR</string><string>en</string></array>
  <key>LSUIElement</key><true/>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
</dict></plist>
PLIST
# Assinatura estável (mantém as permissões de Acessibilidade/Full Disk Access entre builds).
# Defina LG_SIGN_IDENTITY (env ou no arquivo local .build.local, ignorado pelo git) com o nome de um
# certificado de code signing do seu keychain. Sem isso, assina de forma ad hoc (LG_ADHOC=1 força).
[ -f "$(dirname "$0")/.build.local" ] && . "$(dirname "$0")/.build.local"
if [ -z "$LG_ADHOC" ] && [ -n "$LG_SIGN_IDENTITY" ] && security find-identity -p codesigning 2>/dev/null | grep -q "\"$LG_SIGN_IDENTITY\""; then
  codesign --force --sign "$LG_SIGN_IDENTITY" --identifier com.matheus.launchgrid "$APP" && echo "Signed with $LG_SIGN_IDENTITY"
else
  codesign --force --sign - -r='designated => identifier "com.matheus.launchgrid"' "$APP" >/dev/null 2>&1 || codesign --force --sign - "$APP" >/dev/null 2>&1 || true
fi
echo "Built $APP"
if [ "$1" = "--install" ]; then
  pkill -x LaunchGrid 2>/dev/null || true
  rm -rf /Applications/LaunchGrid.app
  cp -R "$APP" /Applications/LaunchGrid.app
  open /Applications/LaunchGrid.app
  echo "Installed to /Applications"
fi
