#!/bin/zsh
# Baut „Mediathek Studio.app“ mit App-Symbol in den Ordner build/.
set -e
cd "$(dirname "$0")"
BUILD="$HOME/Library/Caches/MediathekStudio-Build"
APP="build/Mediathek Studio.app"
VERSION="0.3.0"

./schluessel_erzeugen.sh
swift build --scratch-path "$BUILD" -c release

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BUILD/release/MediathekStudio" "$APP/Contents/MacOS/MediathekStudio"

# App-Symbol aus dem Programm selbst erzeugen
ICONSET="$BUILD/AppIcon.iconset"
rm -rf "$ICONSET"
"$BUILD/release/MediathekStudio" --icon-export "$ICONSET"
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>Mediathek Studio</string>
    <key>CFBundleDisplayName</key><string>Mediathek Studio</string>
    <key>CFBundleIdentifier</key><string>io.github.andicologne.mediathekstudio</string>
    <key>CFBundleExecutable</key><string>MediathekStudio</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>$VERSION</string>
    <key>CFBundleVersion</key><string>$VERSION</string>
    <key>LSMinimumSystemVersion</key><string>15.0</string>
    <key>LSApplicationCategoryType</key><string>public.app-category.entertainment</string>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSHumanReadableCopyright</key><string>GPL v3 – frei und quelloffen</string>
</dict>
</plist>
PLIST

# Ohne Entwickler-Account: lokal signieren, damit macOS die App startet
codesign --force --deep --sign - "$APP"
echo "Fertig: $(pwd)/$APP"
open -R "$APP"
