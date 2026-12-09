# Datenschutz / Privacy Policy

*English version below.*

## Deutsch

Mediathek Studio ist eine kostenlose, quelloffene App ohne Benutzerkonto, ohne Werbung und ohne Telemetrie. Es werden **keine personenbezogenen Daten erhoben, gespeichert oder an den Entwickler übertragen**.

### Welche Verbindungen die App aufbaut

Damit die App funktioniert, ruft sie öffentlich verfügbare Daten direkt bei folgenden Diensten ab. Dabei sieht der jeweilige Dienst – wie bei jedem Webseitenaufruf – die IP-Adresse des Geräts.

| Dienst | Wozu | Was übertragen wird |
|---|---|---|
| MediathekView (`liste.mediathekview.de`) | Aktuelle Filmliste | Nur der Abruf der Liste |
| IMDb (`datasets.imdbws.com`) | Bewertungen und Genres (öffentliche Datensätze) | Nur der Abruf der Datensätze |
| The Movie Database (`api.themoviedb.org`, `image.tmdb.org`) | Kinoposter und Hintergrundbilder | Die IMDb-Kennung des angezeigten Films |
| OMDb (`omdbapi.com`) – nur, wenn der Nutzer einen eigenen Schlüssel einträgt | Weitere Bewertungen | Die IMDb-Kennung des angezeigten Films |
| Websites und Videoserver der Sender (ARD, ZDF, arte, 3sat …) | Vorschaubilder, Prüfung der Sendungsseite, Download der vom Nutzer gewählten Filme | Der Abruf der jeweiligen Seite bzw. Videodatei |

Es gelten die Datenschutzbestimmungen der jeweiligen Dienste.

### Was lokal gespeichert wird

Einstellungen, gespeicherte Filter, die Filmliste und die Bewertungsdaten werden nur auf dem eigenen Gerät gespeichert (macOS: `~/Library`, Windows: `%APPDATA%` und `%LOCALAPPDATA%`). Heruntergeladene Filme landen im vom Nutzer gewählten Ordner. Nichts davon wird an Dritte weitergegeben.

### Kontakt

Fragen bitte als [Issue auf GitHub](https://github.com/AndiCologne/mediathek-studio/issues).

---

## English

Mediathek Studio is a free, open-source app with no user account, no advertising and no telemetry. It **does not collect, store or transmit any personal data to the developer**.

### Network connections

To work, the app retrieves publicly available data directly from the following services. As with any web request, each service can see the device's IP address.

| Service | Purpose | Data sent |
|---|---|---|
| MediathekView (`liste.mediathekview.de`) | Current programme list | List download only |
| IMDb (`datasets.imdbws.com`) | Ratings and genres (public datasets) | Dataset download only |
| The Movie Database (`api.themoviedb.org`, `image.tmdb.org`) | Posters and backdrops | IMDb ID of the displayed film |
| OMDb (`omdbapi.com`) – only if the user enters their own key | Additional ratings | IMDb ID of the displayed film |
| Broadcaster websites and video servers (ARD, ZDF, arte, 3sat …) | Preview images, page check, download of films chosen by the user | Request for the page or video file |

The privacy policies of these services apply.

### Local storage

Settings, saved filters, the programme list and rating data are stored only on the user's device. Downloaded films are saved to a folder chosen by the user. None of this is shared with third parties.

### Contact

Please open an [issue on GitHub](https://github.com/AndiCologne/mediathek-studio/issues).
