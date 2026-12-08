import Foundation

/// Ein Eintrag aus der MediathekView-Filmliste.
struct Film: Identifiable, Hashable, Sendable {
    let id: Int
    let sender: String
    let thema: String
    let titel: String
    let datum: Date?
    let dauer: Int            // Sekunden
    let groesseMB: Int
    let beschreibung: String
    let url: String           // normale Qualität
    let urlHD: String?        // bereits zusammengesetzt
    let urlKlein: String?     // bereits zusammengesetzt
    let website: String
    let untertitel: String?
    let geo: String
    let istNeu: Bool

    // Einmal beim Einlesen berechnet, damit das Filtern schnell bleibt.
    /// Titel und Thema in Kleinbuchstaben (für die Suche)
    let suchText: String
    /// Hörfassungen, Gebärdensprache, Trailer und Ähnliches
    let istSonderfassung: Bool
    /// Deutsche Fassung oder Originalfassung
    let sprachfassung: Sprachfassung

    init(id: Int, sender: String, thema: String, titel: String, datum: Date?, dauer: Int,
         groesseMB: Int, beschreibung: String, url: String, urlHD: String?, urlKlein: String?,
         website: String, untertitel: String?, geo: String, istNeu: Bool) {
        self.id = id
        self.sender = sender
        self.thema = thema
        self.titel = titel
        self.datum = datum
        self.dauer = dauer
        self.groesseMB = groesseMB
        self.beschreibung = beschreibung
        self.url = url
        self.urlHD = urlHD
        self.urlKlein = urlKlein
        self.website = website
        self.untertitel = untertitel
        self.geo = geo
        self.istNeu = istNeu

        let klein = (titel + " " + thema).lowercased()
        suchText = klein
        istSonderfassung = Film.sonderMarken.contains { klein.contains($0) }
        if Film.originalSender.contains(sender) || Film.originalMarken.contains(where: { klein.contains($0) }) {
            sprachfassung = .original
        } else {
            sprachfassung = .deutsch
        }
    }

    private static let sonderMarken = ["hörfassung", "audiodeskription", "gebärdensprache", "klare sprache",
                                       "leichte sprache", "trailer", "making-of", "making of"]
    private static let originalSender: Set<String> = ["ARTE.FR", "ARTE.EN", "ARTE.ES", "ARTE.IT", "ARTE.PL"]
    private static let originalMarken = ["(ov)", " ov ", "originalfassung", "originalversion", "(omu)", " omu",
                                         "original mit untertitel", "(engl.", "english version", "version originale"]

    /// Beste verfügbare Adresse.
    var besteURL: String { urlHD ?? url }

    var minuten: Int { dauer / 60 }

    var dauerText: String {
        guard dauer > 0 else { return "–" }
        let h = dauer / 3600, m = (dauer % 3600) / 60
        return h > 0 ? String(format: "%d:%02d h", h, m) : "\(m) min"
    }

    var sortDatum: Date { datum ?? .distantPast }

    /// Titel ohne Zusätze wie „ - Spielfilm“ oder „(OV)“.
    var bereinigterTitel: String {
        var t = titel
        for trenner in [" | ", " - ", " – "] {
            if let r = t.range(of: trenner) { t = String(t[..<r.lowerBound]) }
        }
        while let r = t.range(of: #"\s*\([^)]*\)\s*$"#, options: .regularExpression) {
            t.removeSubrange(r)
        }
        return t.trimmingCharacters(in: .whitespaces)
    }

    /// Jahreszahlen aus der Beschreibung, z. B. „USA 1998“.
    var jahreInBeschreibung: Set<Int> {
        var ergebnis = Set<Int>()
        let text = beschreibung as NSString
        let regex = Film.jahrRegex
        for m in regex.matches(in: beschreibung, range: NSRange(location: 0, length: text.length)) {
            if let j = Int(text.substring(with: m.range)) { ergebnis.insert(j) }
        }
        return ergebnis
    }

    private static let jahrRegex = try! NSRegularExpression(pattern: #"\b(19[1-9]\d|20[0-4]\d)\b"#)
}

enum Sprachfassung: String, Codable, Sendable {
    case deutsch, original
}

/// Bekannte Sender, gruppiert für die Seitenleiste.
enum SenderGruppe: String, CaseIterable, Identifiable {
    case ard = "ARD"
    case zdf = "ZDF"
    case partner = "Partnersender"
    case dritte = "Dritte Programme"
    case andere = "Weitere"

    var id: String { rawValue }

    static func gruppe(fuer sender: String) -> SenderGruppe {
        switch sender {
        case "ARD", "ARD-alpha", "ONE", "tagesschau24", "Das Erste": return .ard
        case "ZDF", "ZDFneo", "ZDFinfo", "ZDF-tivi", "ZDFtivi": return .zdf
        case "3Sat", "KiKA", "PHOENIX", "Funk.net", "DW": return .partner
        case "BR", "HR", "MDR", "NDR", "RBB", "SR", "SWR", "WDR", "Radio Bremen TV": return .dritte
        default:
            return sender.hasPrefix("ARTE") ? .partner : .andere
        }
    }
}

/// Eine Zeile der Tabelle: Film plus IMDb-Treffer (falls vorhanden).
struct FilmZeile: Identifiable, Hashable, Sendable {
    let film: Film
    let imdb: ImdbTitel?
    /// Dieselbe Sendung von anderen Sendern oder in anderer Fassung
    var alternativen: [Film] = []

    var id: Int { film.id }
    var istSerie: Bool { imdb?.istSerie ?? false }
    /// Sortierschlüssel für die Titel-Spalte (günstig zu berechnen)
    var titel: String { istSerie ? film.thema + " " + film.titel : film.titel }
    var sender: String { film.sender }
    var sortDatum: Date { film.sortDatum }
    var dauer: Int { film.dauer }
    var wertung: Float { imdb?.wertung ?? -1 }
    var jahr: Int { Int(imdb?.jahr ?? 0) }

    /// Große Zeile: „Serie – Folge“ bzw. bereinigter Filmtitel
    var anzeigeTitel: String {
        istSerie ? "\(film.thema) – \(film.episode.titel)" : film.anzeigeTitel
    }

    /// Kleine Zeile: „Staffel 1 · Folge 26“ bzw. „2015 · Action“ oder das Thema
    var anzeigeUnterzeile: String {
        if istSerie {
            let nummer = film.episode.nummerText
            return nummer.isEmpty ? "Serie" : nummer
        }
        if let imdb, imdb.jahr > 0 {
            return ([String(imdb.jahr)] + imdb.genresDeutsch.prefix(2)).joined(separator: " · ")
        }
        return film.thema
    }
}
