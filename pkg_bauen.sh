#!/bin/zsh
# Baut das Installer-Paket für macOS (Apple Silicon) auf diesem Mac.
#
#   ./pkg_bauen.sh                 → build/MediathekStudio-<Version>.pkg
#   ./pkg_bauen.sh --veroeffentlichen
#                                  → zusätzlich als Beta-Version auf GitHub hochladen
#                                    (GitHub baut dann automatisch den Windows-Installer dazu)
#
# ffmpeg wird beim ersten Mal einmalig aus dem Quellcode gebaut (ca. 5 Minuten),
# ohne fremde Bibliotheken – so läuft es auf jedem Mac, auch ohne Homebrew.
set -e
PROJEKT="$(cd "$(dirname "$0")" && pwd)"
cd "$PROJEKT"

VERSION="${VERSION:-0.3.0}"
FFMPEG_VERSION="7.1.1"
CACHE="$HOME/Library/Caches/MediathekStudio-Build"
FFMPEG_ORDNER="$CACHE/ffmpeg-$FFMPEG_VERSION"
PKG="build/MediathekStudio-$VERSION.pkg"
mkdir -p build

if [[ ! -f .tmdb-schluessel ]]; then
  echo "Hinweis: .tmdb-schluessel fehlt – das Paket zeigt keine Kinoposter."
fi

# 1. ffmpeg (nur beim ersten Mal)
if [[ ! -x "$FFMPEG_ORDNER/ffmpeg" ]]; then
  echo "▶ ffmpeg $FFMPEG_VERSION wird gebaut (einmalig, ca. 5 Minuten) …"
  mkdir -p "$CACHE/quelle"
  cd "$CACHE/quelle"
  [[ -f "ffmpeg-$FFMPEG_VERSION.tar.xz" ]] || curl -fsSL "https://ffmpeg.org/releases/ffmpeg-$FFMPEG_VERSION.tar.xz" -o "ffmpeg-$FFMPEG_VERSION.tar.xz"
  rm -rf "ffmpeg-$FFMPEG_VERSION"
  tar xf "ffmpeg-$FFMPEG_VERSION.tar.xz"
  cd "ffmpeg-$FFMPEG_VERSION"
  # Homebrew aus dem Suchpfad nehmen, damit keine fremden Bibliotheken eingebaut werden
  env PATH="/usr/bin:/bin:/usr/sbin:/sbin" PKG_CONFIG_PATH="" ./configure \
    --enable-static --disable-shared --disable-doc --disable-debug --disable-ffplay \
    --disable-sdl2 --disable-xlib --disable-libxcb --disable-lzma --disable-bzlib --disable-iconv \
    --disable-libdrm --disable-vulkan --disable-autodetect \
    --enable-videotoolbox --enable-audiotoolbox --enable-securetransport --enable-zlib \
    --extra-cflags="-mmacosx-version-min=15.0" --extra-ldflags="-mmacosx-version-min=15.0" > /dev/null
  make -j"$(sysctl -n hw.ncpu)" > /dev/null
  mkdir -p "$FFMPEG_ORDNER"
  cp ffmpeg ffprobe LICENSE.md COPYING.LGPLv2.1 "$FFMPEG_ORDNER/"
  cd "$PROJEKT"
fi

# Prüfen: nur Systembibliotheken, https und Apple-Encoder vorhanden
fremd=$(otool -L "$FFMPEG_ORDNER/ffmpeg" | tail -n +2 | grep -v -e "/System/Library/" -e "/usr/lib/" || true)
if [[ -n "$fremd" ]]; then echo "Fehler: ffmpeg hängt von fremden Bibliotheken ab:\n$fremd"; exit 1; fi
"$FFMPEG_ORDNER/ffmpeg" -hide_banner -protocols 2>/dev/null | grep -q "https" || { echo "Fehler: ffmpeg ohne https"; exit 1; }
"$FFMPEG_ORDNER/ffmpeg" -hide_banner -encoders 2>/dev/null | grep -q "hevc_videotoolbox" || { echo "Fehler: ffmpeg ohne hevc_videotoolbox"; exit 1; }
echo "✓ ffmpeg bereit"

# 2. App bauen (mit ffmpeg und Poster-Schlüssel)
echo "▶ App wird gebaut …"
CI=1 VERSION="$VERSION" FFMPEG_ORDNER="$FFMPEG_ORDNER" zsh ./app_bauen.sh > /dev/null
echo "✓ App gebaut"

# 3. Installer-Paket
echo "▶ Installer-Paket wird gebaut …"
ROOT="$CACHE/pkg-root"
rm -rf "$ROOT" && mkdir -p "$ROOT/Applications"
ditto "$CACHE/app/Mediathek Studio.app" "$ROOT/Applications/Mediathek Studio.app"
xattr -cr "$ROOT"
pkgbuild --analyze --root "$ROOT" "$CACHE/komponenten.plist" > /dev/null
plutil -replace 0.BundleIsRelocatable -bool NO "$CACHE/komponenten.plist"
pkgbuild --root "$ROOT" --component-plist "$CACHE/komponenten.plist" \
  --identifier io.github.andicologne.mediathekstudio --version "$VERSION" \
  --install-location / "$PKG" > /dev/null
echo "✓ Fertig: $(pwd)/$PKG ($(du -h "$PKG" | cut -f1))"

# 4. Optional veröffentlichen
if [[ "$1" == "--veroeffentlichen" ]]; then
  TAG="v$VERSION"
  echo "▶ Wird als $TAG auf GitHub veröffentlicht …"
  if gh release view "$TAG" > /dev/null 2>&1; then
    gh release upload "$TAG" "$PKG" --clobber
  else
    gh release create "$TAG" "$PKG" --prerelease --target main \
      --title "Mediathek Studio $VERSION (Beta)" \
      --notes "**macOS 15 oder neuer, Apple Silicon (M1–M5):** \`MediathekStudio-$VERSION.pkg\` herunterladen und öffnen.
Anleitung: https://github.com/AndiCologne/mediathek-studio/wiki/macOS-Installation

**Windows 10/11:** \`MediathekStudio-Setup-$VERSION.exe\` herunterladen und doppelklicken (wird von GitHub in wenigen Minuten ergänzt).
Anleitung: https://github.com/AndiCologne/mediathek-studio/wiki/Windows-Installation

Beide Versionen bringen ffmpeg schon mit."
  fi
  echo "✓ Veröffentlicht: $(gh release view "$TAG" --json url --jq .url)"
fi
open -R "$PKG"
