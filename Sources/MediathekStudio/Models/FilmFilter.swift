import Foundation

/// Was in der Seitenleiste ausgewählt ist.
enum Bereich: Hashable, Sendable {
    case spielfilme
    case serien
    case neu
    case alle
    case sender(String)
    case gespeichert(UUID)
    case downloads

    var titel: String {
        switch self {
        case .spielfilme: return "Spielfilme"
        case .serien: return "Serien"
        case .neu: return "Neu"
        case .alle: return "Alle Sendungen"
        case .sender(let s): return s
        case .gespeichert: return "Eigener Filter"
        case .downloads: return "Downloads"
        }
    }
}

enum Zeitraum: Int, CaseIterable, Identifiable, Codable, Sendable {
    case alle = 0, tag = 1, woche = 7, monat = 30
    var id: Int { rawValue }
    var titel: String {
        switch self {
        case .alle: return "Beliebig"
        case .tag: return "Letzte 24 Stunden"
        case .woche: return "Letzte 7 Tage"
        case .monat: return "Letzte 30 Tage"
        }
    }
}

enum SprachFilter: String, CaseIterable, Identifiable, Codable, Sendable {
    case deutsch, alle, original
    var id: String { rawValue }
    var titel: String {
        switch self {
        case .deutsch: return "Deutsch"
        case .alle: return "Alle"
        case .original: return "Originalfassung"
        }
    }
}

enum InhaltsArt: String, CaseIterable, Identifiable, Codable, Sendable {
    case alles, spielfilme, serien
    var id: String { rawValue }
    var titel: String {
        switch self {
        case .alles: return "Alles"
        case .spielfilme: return "Spielfilme"
        case .serien: return "Serien"
        }
    }
}

/// Alle Filtereinstellungen. Lässt sich als eigener Filter speichern.
struct FilmFilter: Equatable, Codable, Sendable {
    /// Spielfilme, Serien oder alles (gilt außerhalb der Bibliotheks-Bereiche)
    var art: InhaltsArt = .alles
    /// Leer = alle Sender
    var sender: Set<String> = []
    var sprache: SprachFilter = .deutsch
    var mindestMinuten = 0
    /// 0 = keine Obergrenze
    var hoechstMinuten = 0
    var zeitraum: Zeitraum = .alle
    var sonderfassungenAusblenden = true
    /// 0 = egal
    var imdbMindestWertung: Double = 0
    var imdbMindestStimmen = 0
    var nurMitImdb = false
    /// Leer = alle Genres
    var genres: Set<String> = []

    init() {}

    /// Ältere gespeicherte Filter ohne neue Felder bleiben lesbar.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let s = FilmFilter()
        art = try c.decodeIfPresent(InhaltsArt.self, forKey: .art) ?? s.art
        sender = try c.decodeIfPresent(Set<String>.self, forKey: .sender) ?? s.sender
        sprache = try c.decodeIfPresent(SprachFilter.self, forKey: .sprache) ?? s.sprache
        mindestMinuten = try c.decodeIfPresent(Int.self, forKey: .mindestMinuten) ?? s.mindestMinuten
        hoechstMinuten = try c.decodeIfPresent(Int.self, forKey: .hoechstMinuten) ?? s.hoechstMinuten
        zeitraum = try c.decodeIfPresent(Zeitraum.self, forKey: .zeitraum) ?? s.zeitraum
        sonderfassungenAusblenden = try c.decodeIfPresent(Bool.self, forKey: .sonderfassungenAusblenden) ?? s.sonderfassungenAusblenden
        imdbMindestWertung = try c.decodeIfPresent(Double.self, forKey: .imdbMindestWertung) ?? s.imdbMindestWertung
        imdbMindestStimmen = try c.decodeIfPresent(Int.self, forKey: .imdbMindestStimmen) ?? s.imdbMindestStimmen
        nurMitImdb = try c.decodeIfPresent(Bool.self, forKey: .nurMitImdb) ?? s.nurMitImdb
        genres = try c.decodeIfPresent(Set<String>.self, forKey: .genres) ?? s.genres
    }

    /// Ist mehr als die Grundeinstellung gesetzt?
    var istAktiv: Bool { self != FilmFilter() }

    /// Kurze Beschreibungen der aktiven Filter, für die Leiste über der Liste.
    var zusammenfassung: [FilterTeil] {
        var z: [FilterTeil] = []
        if art != .alles { z.append(FilterTeil(id: "art", text: art.titel)) }
        if !sender.isEmpty {
            z.append(FilterTeil(id: "sender", text: sender.count <= 2 ? sender.sorted().joined(separator: ", ") : "\(sender.count) Sender"))
        }
        if sprache != .deutsch { z.append(FilterTeil(id: "sprache", text: sprache == .alle ? "Alle Sprachen" : "Originalfassung")) }
        if mindestMinuten > 0 || hoechstMinuten > 0 {
            let text: String
            switch (mindestMinuten > 0, hoechstMinuten > 0) {
            case (true, true): text = "\(mindestMinuten)–\(hoechstMinuten) min"
            case (true, false): text = "ab \(mindestMinuten) min"
            default: text = "bis \(hoechstMinuten) min"
            }
            z.append(FilterTeil(id: "laenge", text: text))
        }
        if zeitraum != .alle { z.append(FilterTeil(id: "zeitraum", text: zeitraum.titel)) }
        if imdbMindestWertung > 0 { z.append(FilterTeil(id: "wertung", text: String(format: "IMDb ab %.1f", imdbMindestWertung))) }
        if imdbMindestStimmen > 0 { z.append(FilterTeil(id: "stimmen", text: "ab \(imdbMindestStimmen.formatted()) Stimmen")) }
        if nurMitImdb { z.append(FilterTeil(id: "nurImdb", text: "nur mit IMDb")) }
        if !genres.isEmpty {
            let namen = genres.map(ImdbGenre.deutsch).sorted()
            z.append(FilterTeil(id: "genres", text: namen.count <= 2 ? namen.joined(separator: ", ") : "\(namen.count) Genres"))
        }
        if !sonderfassungenAusblenden { z.append(FilterTeil(id: "sonder", text: "mit Hörfassungen")) }
        return z
    }

    /// Setzt einen einzelnen Teil zurück (für das ✕ in der Filter-Leiste).
    mutating func zuruecksetzen(_ id: String) {
        let s = FilmFilter()
        switch id {
        case "art": art = s.art
        case "sender": sender = s.sender
        case "sprache": sprache = s.sprache
        case "laenge": mindestMinuten = 0; hoechstMinuten = 0
        case "zeitraum": zeitraum = s.zeitraum
        case "wertung": imdbMindestWertung = 0
        case "stimmen": imdbMindestStimmen = 0
        case "nurImdb": nurMitImdb = false
        case "genres": genres = s.genres
        case "sonder": sonderfassungenAusblenden = true
        default: break
        }
    }
}

/// Ein Teil der Filter-Zusammenfassung.
struct FilterTeil: Identifiable, Hashable {
    let id: String
    let text: String
}

/// Ein gespeicherter Filter mit Namen.
struct GespeicherterFilter: Identifiable, Codable, Hashable, Sendable {
    var id = UUID()
    var name: String
    var filter: FilmFilter

    static func == (a: Self, b: Self) -> Bool { a.id == b.id && a.name == b.name && a.filter == b.filter }
    func hash(into h: inout Hasher) { h.combine(id) }
}

/// Wendet Seitenleiste, Suche und Filter auf die Filmliste an.
struct FilmAuswahl: Sendable {
    var bereich: Bereich
    var suchtext: String
    var filter: FilmFilter
    /// Vom Nutzer ausgeblendete Sender (nur sichtbar, wenn man den Sender direkt öffnet)
    var ausgeblendet: Set<String> = []

    static let spielfilmMinuten = 70...240

    /// Läuft im Hintergrund und bricht ab, sobald sich die Eingaben ändern.
    static func berechnen(_ regel: FilmAuswahl, filme: [Film], imdb: [Int: ImdbTitel],
                          sortierung: [KeyPathComparator<FilmZeile>], grenze: Int) async -> (zeilen: [FilmZeile], gesamt: Int)? {
        guard var ergebnis = regel.anwenden(auf: filme, imdb: imdb) else { return nil }
        if Task.isCancelled { return nil }
        ergebnis.sort(using: sortierung)
        return (Array(ergebnis.prefix(grenze)), ergebnis.count)
    }

    private func passtArt(_ art: InhaltsArt, minuten: Int, treffer: ImdbTitel?) -> Bool {
        switch art {
        case .alles:
            return true
        case .spielfilme:
            guard Self.spielfilmMinuten.contains(minuten) else { return false }
            return !(treffer?.istSerie ?? false)
        case .serien:
            return treffer?.istSerie ?? false
        }
    }

    func anwenden(auf filme: [Film], imdb: [Int: ImdbTitel]) -> [FilmZeile]? {
        let begriffe = suchtext.lowercased().split(separator: " ").map(String.init)
        let grenze: Date? = filter.zeitraum == .alle ? nil
            : Date().addingTimeInterval(-Double(filter.zeitraum.rawValue) * 86_400)
        let imdbNoetig = filter.nurMitImdb || filter.imdbMindestWertung > 0
            || filter.imdbMindestStimmen > 0 || !filter.genres.isEmpty

        var ergebnis: [FilmZeile] = []
        for (n, f) in filme.enumerated() {
            if n & 0x3FFF == 0 && Task.isCancelled { return nil }
            let treffer = imdb[f.id]
            let minuten = f.minuten

            switch bereich {
            case .spielfilme:
                guard passtArt(.spielfilme, minuten: minuten, treffer: treffer) else { continue }
            case .serien:
                guard passtArt(.serien, minuten: minuten, treffer: treffer) else { continue }
            case .neu:
                guard f.istNeu else { continue }
            case .sender(let s):
                guard f.sender == s else { continue }
                guard passtArt(filter.art, minuten: minuten, treffer: treffer) else { continue }
            case .alle, .gespeichert, .downloads:
                guard passtArt(filter.art, minuten: minuten, treffer: treffer) else { continue }
            }

            if !ausgeblendet.isEmpty && ausgeblendet.contains(f.sender) {
                if case .sender = bereich {} else { continue }
            }
            if !filter.sender.isEmpty && !filter.sender.contains(f.sender) { continue }
            if minuten < filter.mindestMinuten { continue }
            if filter.hoechstMinuten > 0 && minuten > filter.hoechstMinuten { continue }
            if let grenze, f.sortDatum < grenze { continue }
            if filter.sonderfassungenAusblenden && f.istSonderfassung { continue }
            switch filter.sprache {
            case .deutsch: if f.sprachfassung != .deutsch { continue }
            case .original: if f.sprachfassung != .original { continue }
            case .alle: break
            }
            if imdbNoetig {
                guard let treffer else { continue }
                if Double(treffer.wertung) < filter.imdbMindestWertung { continue }
                if Int(treffer.stimmen) < filter.imdbMindestStimmen { continue }
                if !filter.genres.isEmpty && filter.genres.isDisjoint(with: treffer.genres) { continue }
            }
            if !begriffe.isEmpty && begriffe.contains(where: { !f.suchText.contains($0) }) { continue }
            ergebnis.append(FilmZeile(film: f, imdb: treffer))
        }
        return zusammenfassen(ergebnis)
    }

    /// Gleiche Sendungen (anderer Sender, mit Untertitel …) werden eine Zeile.
    /// Die beste Quelle steht vorne, die anderen hängen als Alternativen dran.
    private func zusammenfassen(_ zeilen: [FilmZeile]) -> [FilmZeile]? {
        var position: [String: Int] = [:]
        var ergebnis: [FilmZeile] = []
        ergebnis.reserveCapacity(zeilen.count)
        for (n, z) in zeilen.enumerated() {
            if n & 0x3FFF == 0 && Task.isCancelled { return nil }
            let key = Self.schluessel(z)
            guard let i = position[key] else {
                position[key] = ergebnis.count
                ergebnis.append(z)
                continue
            }
            if Self.punkte(z.film) > Self.punkte(ergebnis[i].film) {
                var neu = z
                neu.alternativen = ergebnis[i].alternativen + [ergebnis[i].film]
                ergebnis[i] = neu
            } else {
                ergebnis[i].alternativen.append(z.film)
            }
        }
        return ergebnis
    }

    private static func schluessel(_ z: FilmZeile) -> String {
        let laenge = z.film.minuten / 4
        if let imdb = z.imdb, !imdb.istSerie { return "m\(imdb.id)" }
        // Serienfolgen und Sendungen ohne IMDb: gleicher Titel, ähnliche Länge
        var titel = z.film.suchText
        if titel.contains("(") {
            titel = Titel.fassungRegex.stringByReplacingMatches(
                in: titel, range: NSRange(titel.startIndex..., in: titel), withTemplate: "")
        }
        return "t\(titel)|\(laenge)"
    }

    /// Welche Quelle ist besser?
    private static func punkte(_ f: Film) -> Int {
        var p = 0
        if f.urlHD != nil { p += 8 }
        if f.titel.range(of: "untertitel", options: .caseInsensitive) == nil { p += 4 }
        if f.geo.isEmpty || f.geo.contains("DE") { p += 2 }
        if f.istSonderfassung { p -= 10 }
        return p
    }
}
