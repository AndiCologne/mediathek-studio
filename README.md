<p align="center">
  <img src="docs/banner.svg" alt="Mediathek Studio" width="100%">
</p>

# Mediathek Studio

Eine moderne App für macOS und Windows für die Mediatheken von ARD, ZDF, arte, 3sat und den
Dritten Programmen. Filme suchen, auswählen, herunterladen und platzsparend
auf einer SSD, einer internen Platte oder einem NAS ablegen.

> Status: frühe Entwicklung (Version 0.3).

<p align="center">
  <img src="docs/screenshot.png" alt="Mediathek Studio: Filmliste mit IMDb-Bewertungen und Detailansicht mit Kinoposter" width="100%">
</p>

## Download

| | |
|---|---|
| **Windows 10/11** (Beta) | [Installer herunterladen](https://github.com/AndiCologne/mediathek-studio/releases) · [Anleitung](https://github.com/AndiCologne/mediathek-studio/wiki/Windows-Installation) |
| **macOS 15+** | [Selbst bauen](https://github.com/AndiCologne/mediathek-studio/wiki/Selbst-kompilieren) |

## Funktionen

- Aktuelle Filmliste von MediathekView (alle drei Stunden neu)
- Seitenleiste mit Spielfilmen, Serien, neuen Sendungen und allen Sendern
- Suche nach Titel und Thema
- Filter für Sender, Sprache, Länge, Zeitraum, IMDb-Bewertung, Stimmen und Genre –
  als eigene Filter speicherbar
- IMDb-Bewertung und Genre zu jedem erkannten Film
- Original-Kinoposter und Hintergrundbilder von TMDB, optional Rotten Tomatoes und Metacritic (mit eigenem kostenlosen OMDb-Schlüssel)
- Download-Warteschlange: beste Videospur, deutsche Tonspur ohne Hörfassung
- Umwandlung mit ffmpeg und dem Hardware-Encoder des Mac, Presets wie bei HandBrake
- Serien als „Serie – Folgentitel“ mit Staffel und Folge
- Gleiche Sendungen von mehreren Sendern erscheinen nur einmal, die beste Quelle wird geladen
- Ablage auf SSD, interner Platte oder NAS, mit NFO, Poster und Hintergrundbild –
  so, wie Plex, Jellyfin, Emby, Kodi und Infuse es erwarten:
  - Filme: `Titel (Jahr)/Titel (Jahr).mp4`
  - Serien: `Serie/Season 01/Serie - S01E26 - Folgentitel.mp4`

**Geplant**
- Automatische Downloads nach gespeichertem Filter
- ffmpeg in der App mitliefern

## Voraussetzungen

- macOS 15 oder neuer, Apple Silicon empfohlen
- Zum Selbstbauen: Xcode 16 oder neuer

## Selbst bauen

Eine ausführliche Schritt-für-Schritt-Anleitung, auch ohne Programmierkenntnisse,
steht im Wiki: **[Mediathek Studio selbst bauen](https://github.com/AndiCologne/mediathek-studio/wiki/Selbst-kompilieren)**

Kurzfassung für Eilige:

```bash
./run.sh          # bauen und direkt starten
./app_bauen.sh    # „Mediathek Studio.app“ im Ordner build/ erzeugen
```

ffmpeg muss vorerst installiert sein: `brew install ffmpeg`

Für Kinoposter beim Selbstbauen einen eigenen TMDB-Schlüssel in die Datei
`.tmdb-schluessel` im Projektordner schreiben (sie wird nicht eingecheckt).
Ohne Datei läuft die App trotzdem; dann lässt sich ein Schlüssel in den
Einstellungen eintragen.

## Quellen und Dank

- Filmliste: [MediathekView](https://mediathekview.de) – vielen Dank an das Team
- Poster: [TMDB](https://www.themoviedb.org) – diese App nutzt die TMDB-API,
  ist aber nicht von TMDB unterstützt oder zertifiziert
- Bewertungen: [IMDb Non-Commercial Datasets](https://developer.imdb.com/non-commercial-datasets/)
  (nur für nicht-kommerzielle Nutzung)

Die Inhalte gehören den jeweiligen Sendern. Die App lädt nur, was in den
Mediatheken frei verfügbar ist, für die private Nutzung.

## Datenschutz und Signierung

- [Datenschutzerklärung / Privacy Policy](PRIVACY.md)
- [Code Signing Policy](CODE_SIGNING.md)

## Lizenz

GPL v3 – siehe [LICENSE](LICENSE).
