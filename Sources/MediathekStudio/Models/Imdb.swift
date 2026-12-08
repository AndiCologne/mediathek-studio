import Foundation

/// Ein Titel aus den IMDb-Daten (stark verkleinert).
struct ImdbTitel: Codable, Hashable, Sendable {
    let id: Int32          // tt1234567 → 1234567
    let typ: UInt8         // 0 Film, 1 TV-Film, 2 Serie, 3 Miniserie
    let jahr: Int16
    let laufzeit: Int16    // Minuten, 0 = unbekannt
    let wertung: Float
    let stimmen: Int32
    let genres: [String]
    let titel: String

    var tconst: String {
        let zahl = String(id)
        return "tt" + String(repeating: "0", count: max(0, 7 - zahl.count)) + zahl
    }
    var url: URL { URL(string: "https://www.imdb.com/title/\(tconst)/")! }
    var istSerie: Bool { typ >= 2 }
    var genresDeutsch: [String] { genres.map(ImdbGenre.deutsch) }

    var stimmenText: String {
        let s = Int(stimmen)
        if s >= 1_000_000 { return String(format: "%.1f Mio.", Double(s) / 1_000_000) }
        if s >= 1_000 { return "\(s / 1_000) Tsd." }
        return "\(s)"
    }

    var typText: String {
        switch typ {
        case 0: return "Spielfilm"
        case 1: return "TV-Film"
        case 2: return "Serie"
        default: return "Miniserie"
        }
    }
}

/// Gespeicherter Suchindex über die IMDb-Daten.
struct ImdbIndex: Codable, Sendable {
    var titel: [ImdbTitel]
    /// normalisierter Titel → Positionen in `titel`
    var schluessel: [String: [Int32]]
    var stand: Date

    var genres: [String] {
        Array(Set(titel.flatMap(\.genres))).sorted { ImdbGenre.deutsch($0) < ImdbGenre.deutsch($1) }
    }

    /// Vereinheitlicht Titel für den Vergleich: klein, ohne Akzente und Satzzeichen.
    static func normalisieren(_ s: String) -> String {
        let gefaltet = s.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive],
                                 locale: Locale(identifier: "de_DE"))
        var aus = String.UnicodeScalarView()
        var leer = true
        for z in gefaltet.unicodeScalars {
            if CharacterSet.alphanumerics.contains(z) {
                aus.append(z); leer = false
            } else if !leer {
                aus.append(" "); leer = true
            }
        }
        var ergebnis = String(aus)
        if ergebnis.hasSuffix(" ") { ergebnis.removeLast() }
        return ergebnis
    }
}

enum ImdbGenre {
    static let namen: [String: String] = [
        "Action": "Action", "Adult": "Erotik", "Adventure": "Abenteuer", "Animation": "Animation",
        "Biography": "Biografie", "Comedy": "Komödie", "Crime": "Krimi", "Documentary": "Dokumentation",
        "Drama": "Drama", "Family": "Familie", "Fantasy": "Fantasy", "Film-Noir": "Film noir",
        "Game-Show": "Spielshow", "History": "Historie", "Horror": "Horror", "Music": "Musik",
        "Musical": "Musical", "Mystery": "Mystery", "News": "Nachrichten", "Reality-TV": "Reality-TV",
        "Romance": "Liebesfilm", "Sci-Fi": "Science-Fiction", "Short": "Kurzfilm", "Sport": "Sport",
        "Talk-Show": "Talkshow", "Thriller": "Thriller", "War": "Kriegsfilm", "Western": "Western"
    ]
    static func deutsch(_ g: String) -> String { namen[g] ?? g }
}
