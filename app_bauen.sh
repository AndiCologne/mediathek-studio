#!/bin/zsh
# Baut „Mediathek Studio.app“ mit App-Symbol in den Ordner build/.
set -e
cd "$(dirname "$0")"
BUILD="$HOME/Library/Caches/MediathekStudio-Build"
# Die App wird außerhalb von iCloud gebaut: iCloud hängt Zusatzinfos an Dateien,
# mit denen sich die App nicht signieren lässt („detritus not allowed“).
APP="$BUILD/app/Mediathek Studio.app"
VERSION="${VERSION:-0.3.0}"

zsh ./schluessel_erzeugen.sh
swift build --scratch-path "$BUILD" -c release

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BUILD/release/MediathekStudio" "$APP/Contents/MacOS/MediathekStudio"

# App-Symbol aus dem Programm selbst erzeugen
ICONSET="$BUILD/AppIcon.iconset"
rm -rf "$ICONSET"
"$BUILD/release/MediathekStudio" --icon-export "$ICONSET"
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"

# Optional: eigenes ffmpeg/ffprobe mitliefern (FFMPEG_ORDNER=...), sonst nutzt die App Homebrew
if [[ -n "$FFMPEG_ORDNER" ]]; then
  cp "$FFMPEG_ORDNER/ffmpeg" "$FFMPEG_ORDNER/ffprobe" "$APP/Contents/MacOS/"
  mkdir -p "$APP/Contents/Resources/ffmpeg"
  cp "$FFMPEG_ORDNER"/LICENSE* "$APP/Contents/Resources/ffmpeg/" 2>/dev/null || true
fi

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
xattr -cr "$APP"
codesign --force --deep --sign - "$APP"

# Kopie in den Projektordner (build/)
mkdir -p build
rm -rf "build/Mediathek Studio.app"
ditto "$APP" "build/Mediathek Studio.app"
echo "Fertig: $(pwd)/build/Mediathek Studio.app"
[[ -z "$CI" ]] && open -R "build/Mediathek Studio.app" || true
