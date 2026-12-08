#!/bin/zsh
# Schreibt den TMDB-Schlüssel aus .tmdb-schluessel in eine Swift-Datei,
# die nicht ins Git kommt. Ohne Datei bleibt der Schlüssel leer –
# dann kann man in den Einstellungen einen eigenen eintragen.
cd "$(dirname "$0")"
KEY=""
[[ -f .tmdb-schluessel ]] && KEY=$(tr -d '[:space:]' < .tmdb-schluessel)
[[ -n "$TMDB_SCHLUESSEL" ]] && KEY="$TMDB_SCHLUESSEL"   # z. B. aus GitHub Actions
mkdir -p Sources/MediathekStudio/Generiert
cat > Sources/MediathekStudio/Generiert/EingebauteSchluessel.swift <<SWIFT
// Automatisch erzeugt von schluessel_erzeugen.sh – nicht einchecken.
enum EingebauteSchluessel {
    static let tmdb = "$KEY"
}
SWIFT
