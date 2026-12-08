#!/bin/zsh
# Baut Mediathek Studio und startet die App (zum Entwickeln und Testen).
# Die Bau-Dateien liegen außerhalb von iCloud, damit nichts synchronisiert wird.
set -e
cd "$(dirname "$0")"
BUILD="$HOME/Library/Caches/MediathekStudio-Build"
zsh ./schluessel_erzeugen.sh
swift build --scratch-path "$BUILD" -c release
"$BUILD/release/MediathekStudio"
