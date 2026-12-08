import Foundation
import SwiftUI
import AppKit

// MARK: - Vorschaubild der Sendungsseite

/// Holt das Vorschaubild (og:image) von der Sendungsseite der Mediathek.
actor VorschauLader {
    static let shared = VorschauLader()
    private var cache: [String: URL?] = [:]

    func bildURL(seite: String) async -> URL? {
        if let bekannt = cache[seite] { return bekannt }
        guard !seite.isEmpty, let url = URL(string: seite) else { return nil }
        var anfrage = URLRequest(url: url)
        anfrage.timeoutInterval = 10
        anfrage.setValue("Mozilla/5.0 (Macintosh) MediathekStudio", forHTTPHeaderField: "User-Agent")
        var ergebnis: URL?
        do {
            let (daten, _) = try await URLSession.shared.data(for: anfrage)
            ergebnis = Self.ogImage(in: daten, basis: url)
        } catch {
            ergebnis = nil
        }
        cache[seite] = ergebnis
        return ergebnis
    }

    static func ogImage(in daten: Data, basis: URL) -> URL? {
        let html = String(decoding: daten.prefix(500_000), as: UTF8.self)
        let muster = [
            #"<meta[^>]+property=["']og:image["'][^>]*content=["']([^"']+)["']"#,
            #"<meta[^>]+content=["']([^"']+)["'][^>]*property=["']og:image["']"#,
            #"<meta[^>]+name=["']twitter:image["'][^>]*content=["']([^"']+)["']"#
        ]
        for m in muster {
            guard let regex = try? NSRegularExpression(pattern: m, options: .caseInsensitive),
                  let treffer = regex.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
                  let r = Range(treffer.range(at: 1), in: html) else { continue }
            let adresse = String(html[r]).replacingOccurrences(of: "&amp;", with: "&")
            if let url = URL(string: adresse, relativeTo: basis)?.absoluteURL { return url }
        }
        return nil
    }
}

// MARK: - Sendungsseite

/// Prüft, ob die Sendungsseite noch existiert.
/// 3sat und arte löschen ihre Seiten oft, das Video bleibt aber abrufbar.
actor SeitenPruefer {
    static let shared = SeitenPruefer()

    enum Ergebnis: Equatable, Sendable {
        case online(URL)
        case weg
        case unbekannt
    }

    private var cache: [String: Ergebnis] = [:]

    func pruefen(_ adresse: String) async -> Ergebnis {
        if let bekannt = cache[adresse] { return bekannt }
        guard !adresse.isEmpty, var url = URL(string: adresse) else { return .weg }
        // Alte http-Links auf https umstellen
        if url.scheme == "http", var teile = URLComponents(url: url, resolvingAgainstBaseURL: false) {
            teile.scheme = "https"
            url = teile.url ?? url
        }
        var ergebnis = Ergebnis.unbekannt
        for methode in ["HEAD", "GET"] {
            var anfrage = URLRequest(url: url)
            anfrage.httpMethod = methode
            anfrage.timeoutInterval = 8
            anfrage.setValue("Mozilla/5.0 (Macintosh) MediathekStudio", forHTTPHeaderField: "User-Agent")
            guard let antwort = try? await URLSession.shared.data(for: anfrage),
                  let http = antwort.1 as? HTTPURLResponse else { break }
            switch http.statusCode {
            case 200..<400: ergebnis = .online(http.url ?? url)
            case 404, 410: ergebnis = .weg
            case 405, 501: continue          // HEAD nicht erlaubt → mit GET erneut
            default: ergebnis = .unbekannt   // z. B. 429 (zu viele Anfragen)
            }
            break
        }
        if ergebnis != .unbekannt { cache[adresse] = ergebnis }
        return ergebnis
    }
}

enum Sendungsseite {
    /// Suche in der Mediathek des Senders, falls die Seite nicht mehr existiert.
    static func suche(fuer film: Film, titel: String) -> (name: String, url: URL)? {
        let begriff = titel.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? titel
        let pfad = titel.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? titel
        let s = film.sender
        let ziel: (String, String)?
        if s == "3Sat" {
            ziel = ("3sat", "https://www.3sat.de/suche?q=\(begriff)")
        } else if s.hasPrefix("ARTE") {
            let sprache = s == "ARTE.FR" ? "fr" : (s == "ARTE.EN" ? "en" : "de")
            ziel = ("arte", "https://www.arte.tv/\(sprache)/search/?q=\(begriff)")
        } else if s.hasPrefix("ZDF") || s == "PHOENIX" {
            ziel = ("ZDF", "https://www.zdf.de/suche?q=\(begriff)")
        } else if s == "KiKA" {
            ziel = ("KiKA", "https://www.kika.de/suche?q=\(begriff)")
        } else {
            ziel = ("ARD", "https://www.ardmediathek.de/suche/\(pfad)")
        }
        guard let ziel, let url = URL(string: ziel.1) else { return nil }
        return (ziel.0, url)
    }

    /// Öffnet die Seite – oder, wenn es sie nicht mehr gibt, die Suche beim Sender.
    @MainActor
    static func oeffnen(_ film: Film, titel: String) async {
        switch await SeitenPruefer.shared.pruefen(film.website) {
        case .online(let url):
            NSWorkspace.shared.open(url)
        case .weg:
            if let suche = suche(fuer: film, titel: titel) { NSWorkspace.shared.open(suche.url) }
        case .unbekannt:
            if let url = URL(string: film.website) { NSWorkspace.shared.open(url) }
        }
    }
}

// MARK: - Weitere Bewertungen (optional, mit eigenem OMDb-Schlüssel)

struct OmdbDaten: Sendable, Equatable {
    var rottenTomatoes: String?
    var metacritic: String?
    var regie: String?
    var darsteller: String?
    var auszeichnungen: String?
    var poster: URL?
}

actor OmdbLader {
    static let shared = OmdbLader()
    private var cache: [String: OmdbDaten] = [:]

    private struct Antwort: Decodable {
        struct Bewertung: Decodable { let Source: String; let Value: String }
        let Response: String
        let Ratings: [Bewertung]?
        let Director: String?
        let Actors: String?
        let Awards: String?
        let Poster: String?
    }

    func laden(imdbID: String, schluessel: String) async -> OmdbDaten? {
        guard !schluessel.isEmpty else { return nil }
        if let bekannt = cache[imdbID] { return bekannt }
        var teile = URLComponents(string: "https://www.omdbapi.com/")!
        teile.queryItems = [URLQueryItem(name: "i", value: imdbID), URLQueryItem(name: "apikey", value: schluessel)]
        guard let url = teile.url,
              let antwort = try? await URLSession.shared.data(from: url),
              let a = try? JSONDecoder().decode(Antwort.self, from: antwort.0),
              a.Response == "True" else { return nil }
        func sinnvoll(_ s: String?) -> String? { (s == nil || s == "N/A") ? nil : s }
        let ergebnis = OmdbDaten(
            rottenTomatoes: a.Ratings?.first { $0.Source == "Rotten Tomatoes" }?.Value,
            metacritic: a.Ratings?.first { $0.Source == "Metacritic" }?.Value,
            regie: sinnvoll(a.Director),
            darsteller: sinnvoll(a.Actors),
            auszeichnungen: sinnvoll(a.Awards),
            poster: sinnvoll(a.Poster).flatMap(URL.init(string:))
        )
        cache[imdbID] = ergebnis
        return ergebnis
    }
}

// MARK: - Kinoposter (TMDB, ersatzweise OMDb)

struct FilmBilder: Sendable, Equatable {
    var poster: URL?
    var hintergrund: URL?
}

/// Holt das Original-Poster und ein Hintergrundbild.
/// Braucht einen kostenlosen Schlüssel von TMDB (bevorzugt) oder OMDb.
actor BilderLader {
    static let shared = BilderLader()
    private var cache: [Int32: FilmBilder] = [:]

    private struct TmdbAntwort: Decodable {
        struct Eintrag: Decodable {
            let poster_path: String?
            let backdrop_path: String?
        }
        let movie_results: [Eintrag]?
        let tv_results: [Eintrag]?
    }

    func bilder(fuer imdb: ImdbTitel) async -> FilmBilder {
        if let bekannt = cache[imdb.id] { return bekannt }
        let d = UserDefaults.standard
        let eigener = (d.string(forKey: "tmdbSchluessel") ?? "").trimmingCharacters(in: .whitespaces)
        // Eigener Schlüssel hat Vorrang, sonst der eingebaute
        let tmdb = eigener.isEmpty ? EingebauteSchluessel.tmdb : eigener
        let omdb = (d.string(forKey: "omdbSchluessel") ?? "").trimmingCharacters(in: .whitespaces)

        var ergebnis = FilmBilder()
        if !tmdb.isEmpty {
            ergebnis = await tmdbBilder(imdb: imdb, schluessel: tmdb)
        }
        if ergebnis.poster == nil, !omdb.isEmpty,
           let daten = await OmdbLader.shared.laden(imdbID: imdb.tconst, schluessel: omdb) {
            ergebnis.poster = daten.poster
        }
        if !tmdb.isEmpty || !omdb.isEmpty { cache[imdb.id] = ergebnis }
        return ergebnis
    }

    private func tmdbBilder(imdb: ImdbTitel, schluessel: String) async -> FilmBilder {
        var teile = URLComponents(string: "https://api.themoviedb.org/3/find/\(imdb.tconst)")!
        var parameter = [URLQueryItem(name: "external_source", value: "imdb_id"),
                         URLQueryItem(name: "language", value: "de-DE")]
        // Langer Schlüssel = „Lese-Token“ (Bearer), kurzer = API-Schlüssel
        let istToken = schluessel.count > 40
        if !istToken { parameter.append(URLQueryItem(name: "api_key", value: schluessel)) }
        teile.queryItems = parameter
        guard let url = teile.url else { return FilmBilder() }
        var anfrage = URLRequest(url: url)
        anfrage.timeoutInterval = 10
        if istToken { anfrage.setValue("Bearer \(schluessel)", forHTTPHeaderField: "Authorization") }
        guard let antwort = try? await URLSession.shared.data(for: anfrage),
              let a = try? JSONDecoder().decode(TmdbAntwort.self, from: antwort.0) else { return FilmBilder() }
        let eintrag = imdb.istSerie ? (a.tv_results?.first ?? a.movie_results?.first)
                                    : (a.movie_results?.first ?? a.tv_results?.first)
        func bild(_ pfad: String?, _ groesse: String) -> URL? {
            guard let pfad, !pfad.isEmpty else { return nil }
            return URL(string: "https://image.tmdb.org/t/p/\(groesse)\(pfad)")
        }
        return FilmBilder(poster: bild(eintrag?.poster_path, "w500"),
                          hintergrund: bild(eintrag?.backdrop_path, "w1280"))
    }
}

/// Kleiner Zwischenspeicher für geladene Bilder.
actor BildCache {
    static let shared = BildCache()
    private var bilder: [URL: Data] = [:]

    func daten(_ url: URL) async -> Data? {
        if let d = bilder[url] { return d }
        guard let antwort = try? await URLSession.shared.data(from: url),
              (antwort.1 as? HTTPURLResponse)?.statusCode ?? 200 == 200 else { return nil }
        if bilder.count > 80 { bilder.removeAll() }
        bilder[url] = antwort.0
        return antwort.0
    }
}

// MARK: - Ablage auf dem Ziellaufwerk

/// Wo eine Sendung landet. Aufbau wie bei Plex, Jellyfin, Kodi und Infuse:
/// Filme:  Ziel/Titel (Jahr)/Titel (Jahr).mp4
/// Serien: Ziel/Serie/Season 01/Serie - S01E26 - Folgentitel.mp4
struct Ablageort {
    let ordner: URL
    let name: String
    let posterDatei: URL
    let fanartDatei: URL
    /// Nur bei Serien: Ordner der Serie (für tvshow.nfo)
    let serienOrdner: URL?

    var video: URL { ordner.appendingPathComponent(name + ".mp4") }
    var teil: URL { ordner.appendingPathComponent(name + ".teil.mp4") }
    var nfo: URL { ordner.appendingPathComponent(name + ".nfo") }
}

enum Ablage {
    static func istSerie(_ imdb: ImdbTitel?) -> Bool { imdb?.istSerie ?? false }

    /// Anzeigename, z. B. „Spectre (2015)“ oder „Nord bei Nordwest - S01E26 - Haare? Hartmann!“
    static func name(film: Film, imdb: ImdbTitel?) -> String {
        if istSerie(imdb) {
            let serie = dateiname(film.thema)
            let ep = film.episode
            if let k = ep.kuerzel { return dateiname("\(serie) - \(k) - \(ep.titel)") }
            return dateiname("\(serie) - \(ep.titel)")
        }
        let titel = film.anzeigeTitel
        if let jahr = imdb?.jahr, jahr > 0 { return dateiname("\(titel) (\(jahr))") }
        return dateiname(titel)
    }

    static func ort(film: Film, imdb: ImdbTitel?, basis: URL, eigenerOrdner: Bool) -> Ablageort {
        let dateiName = Ablage.name(film: film, imdb: imdb)
        if istSerie(imdb) {
            let serie = basis.appendingPathComponent(dateiname(film.thema), isDirectory: true)
            var ordner = serie
            if let staffel = film.episode.staffel {
                ordner = serie.appendingPathComponent(String(format: "Season %02d", staffel), isDirectory: true)
            }
            return Ablageort(ordner: ordner, name: dateiName,
                             posterDatei: serie.appendingPathComponent("poster.jpg"),
                             fanartDatei: serie.appendingPathComponent("fanart.jpg"),
                             serienOrdner: serie)
        }
        let ordner = eigenerOrdner ? basis.appendingPathComponent(dateiName, isDirectory: true) : basis
        return Ablageort(ordner: ordner, name: dateiName,
                         posterDatei: ordner.appendingPathComponent(eigenerOrdner ? "poster.jpg" : dateiName + "-poster.jpg"),
                         fanartDatei: ordner.appendingPathComponent(eigenerOrdner ? "fanart.jpg" : dateiName + "-fanart.jpg"),
                         serienOrdner: nil)
    }

    /// Entfernt Zeichen, die auf Mac, Windows oder NAS stören.
    static func dateiname(_ s: String) -> String {
        let verboten = CharacterSet(charactersIn: "/\\:*?\"<>|").union(.newlines).union(.controlCharacters)
        var t = s.components(separatedBy: verboten).joined(separator: " ")
        while t.contains("  ") { t = t.replacingOccurrences(of: "  ", with: " ") }
        t = t.trimmingCharacters(in: CharacterSet(charactersIn: " ."))
        if t.count > 120 { t = String(t.prefix(120)).trimmingCharacters(in: .whitespaces) }
        return t.isEmpty ? "Film" : t
    }

    private static func xml(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }

    private static func bewertung(_ imdb: ImdbTitel) -> [String] {
        ["  <uniqueid type=\"imdb\" default=\"true\">\(imdb.tconst)</uniqueid>",
         "  <ratings>",
         "    <rating name=\"imdb\" max=\"10\" default=\"true\">",
         "      <value>\(String(format: "%.1f", imdb.wertung))</value>",
         "      <votes>\(imdb.stimmen)</votes>",
         "    </rating>",
         "  </ratings>"]
    }

    /// NFO-Datei im Kodi-Format (auch Jellyfin, Emby, Infuse).
    static func nfo(film: Film, imdb: ImdbTitel?) -> String {
        let serie = istSerie(imdb)
        let wurzel = serie ? "episodedetails" : "movie"
        var z = ["<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>", "<\(wurzel)>"]
        if serie {
            let ep = film.episode
            z.append("  <title>\(xml(ep.titel))</title>")
            z.append("  <showtitle>\(xml(film.thema))</showtitle>")
            if let s = ep.staffel { z.append("  <season>\(s)</season>") }
            if let f = ep.folge { z.append("  <episode>\(f)</episode>") }
        } else {
            z.append("  <title>\(xml(film.anzeigeTitel))</title>")
            if let imdb {
                z.append("  <originaltitle>\(xml(imdb.titel))</originaltitle>")
                if imdb.jahr > 0 { z.append("  <year>\(imdb.jahr)</year>") }
            }
        }
        z.append("  <plot>\(xml(film.beschreibung))</plot>")
        z.append("  <runtime>\(film.minuten)</runtime>")
        z.append("  <studio>\(xml(film.sender))</studio>")
        if let datum = film.datum {
            let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"
            z.append("  <aired>\(f.string(from: datum))</aired>")
        }
        if let imdb {
            for g in imdb.genresDeutsch { z.append("  <genre>\(xml(g))</genre>") }
            if !serie { z += bewertung(imdb) }
        }
        z.append("</\(wurzel)>")
        return z.joined(separator: "\n") + "\n"
    }

    /// tvshow.nfo für den Serienordner.
    static func serienNfo(film: Film, imdb: ImdbTitel) -> String {
        var z = ["<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>", "<tvshow>"]
        z.append("  <title>\(xml(film.thema))</title>")
        z.append("  <originaltitle>\(xml(imdb.titel))</originaltitle>")
        if imdb.jahr > 0 { z.append("  <year>\(imdb.jahr)</year>") }
        for g in imdb.genresDeutsch { z.append("  <genre>\(xml(g))</genre>") }
        z += bewertung(imdb)
        z.append("</tvshow>")
        return z.joined(separator: "\n") + "\n"
    }

    /// Schreibt NFO, Kinoposter/Hintergrund oder ein selbst erzeugtes Poster.
    @MainActor
    static func metadatenSchreiben(film: Film, imdb: ImdbTitel?, ort: Ablageort) async {
        let fm = FileManager.default
        try? nfo(film: film, imdb: imdb).write(to: ort.nfo, atomically: true, encoding: .utf8)
        if let serie = ort.serienOrdner, let imdb {
            let datei = serie.appendingPathComponent("tvshow.nfo")
            if !fm.fileExists(atPath: datei.path) {
                try? serienNfo(film: film, imdb: imdb).write(to: datei, atomically: true, encoding: .utf8)
            }
        }

        // Original-Poster und Hintergrund (TMDB, ersatzweise OMDb)
        var bilder = FilmBilder()
        if let imdb { bilder = await BilderLader.shared.bilder(fuer: imdb) }
        if !fm.fileExists(atPath: ort.posterDatei.path),
           let url = bilder.poster, let daten = await BildCache.shared.daten(url) {
            try? daten.write(to: ort.posterDatei)
        }
        if !fm.fileExists(atPath: ort.fanartDatei.path),
           let url = bilder.hintergrund, let daten = await BildCache.shared.daten(url) {
            try? daten.write(to: ort.fanartDatei)
        }

        // Sonst: Vorschaubild der Sendung
        var hintergrund: NSImage?
        let vorschauErlaubt = UserDefaults.standard.object(forKey: "vorschaubilder") as? Bool ?? true
        if vorschauErlaubt, let bild = await VorschauLader.shared.bildURL(seite: film.website),
           let daten = await BildCache.shared.daten(bild),
           let image = NSImage(data: daten) {
            hintergrund = image
            if !fm.fileExists(atPath: ort.fanartDatei.path) { try? daten.write(to: ort.fanartDatei) }
        }
        guard !fm.fileExists(atPath: ort.posterDatei.path) else { return }

        let poster = PosterView(titel: posterTitel(film: film, imdb: imdb),
                                unterzeile: posterUnterzeile(film: film, imdb: imdb),
                                hintergrund: hintergrund)
            .frame(width: 400, height: 600)
        let renderer = ImageRenderer(content: poster)
        renderer.scale = 2
        if let bild = renderer.nsImage, let jpg = jpeg(bild) {
            try? jpg.write(to: ort.posterDatei)
        }
    }

    static func posterTitel(film: Film, imdb: ImdbTitel?) -> String {
        istSerie(imdb) ? film.thema : film.anzeigeTitel
    }

    static func posterUnterzeile(film: Film, imdb: ImdbTitel?) -> String {
        if istSerie(imdb) { return film.episode.nummerText }
        var teile: [String] = []
        if let jahr = imdb?.jahr, jahr > 0 { teile.append(String(jahr)) }
        if let g = imdb?.genresDeutsch.first { teile.append(g) }
        if teile.isEmpty { teile.append(film.sender) }
        return teile.joined(separator: " · ")
    }

    static func jpeg(_ bild: NSImage) -> Data? {
        guard let tiff = bild.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) else { return nil }
        return rep.representation(using: .jpeg, properties: [.compressionFactor: 0.88])
    }
}
