import Foundation

/// Staffel, Folge und Folgentitel einer Serienfolge.
struct EpisodenInfo: Hashable, Sendable {
    let staffel: Int?
    let folge: Int?
    let titel: String

    /// „Staffel 1 · Folge 26“, „Folge 20“ oder leer
    var nummerText: String {
        switch (staffel, folge) {
        case let (s?, f?): return "Staffel \(s) · Folge \(f)"
        case let (nil, f?): return "Folge \(f)"
        case let (s?, nil): return "Staffel \(s)"
        default: return ""
        }
    }

    /// „S01E26“, „E20“ oder nil
    var kuerzel: String? {
        switch (staffel, folge) {
        case let (s?, f?): return String(format: "S%02dE%02d", s, f)
        case let (nil, f?): return String(format: "E%02d", f)
        default: return nil
        }
    }
}

extension Film {
    // MARK: Spielfilm-Titel

    /// Titel ohne Zusätze wie „ - Spielfilm, USA 2016“ oder „(mit Untertitel)“.
    /// „James Bond 007 - Spectre“ bleibt erhalten.
    var anzeigeTitel: String {
        var t = Titel.fassungRegex.stringByReplacingMatches(
            in: titel, range: NSRange(titel.startIndex..., in: titel), withTemplate: "")
        // Hinten angehängte Teile prüfen und überflüssige entfernen
        while let r = t.range(of: #"\s+[-–|]\s+(?!.*\s[-–|]\s)"#, options: .regularExpression) {
            let rest = String(t[r.upperBound...]).trimmingCharacters(in: .whitespaces)
            guard Titel.istZusatz(rest) else { break }
            t = String(t[..<r.lowerBound])
        }
        t = t.trimmingCharacters(in: Titel.trenner)
        return t.isEmpty ? titel : t
    }

    // MARK: Serien

    /// Liest Staffel, Folge und Folgentitel aus dem Titel.
    var episode: EpisodenInfo {
        var rest = titel
        var staffel: Int?
        var folge: Int?

        for muster in Titel.folgenMuster {
            let ns = rest as NSString
            guard let m = muster.regex.firstMatch(in: rest, range: NSRange(location: 0, length: ns.length)) else { continue }
            func zahl(_ i: Int) -> Int? {
                guard i < m.numberOfRanges, m.range(at: i).location != NSNotFound else { return nil }
                return Int(ns.substring(with: m.range(at: i)))
            }
            if muster.mitStaffel {
                staffel = zahl(1); folge = zahl(2)
            } else {
                folge = zahl(1)
            }
            rest = ns.replacingCharacters(in: m.range, with: " ")
            break
        }

        // Seriennamen am Anfang oder Ende des Folgentitels entfernen
        if !thema.isEmpty {
            let name = NSRegularExpression.escapedPattern(for: thema)
            for muster in [#"^\s*"# + name + #"\s*[-–|:·]?\s*"#, #"\s*[-–|:·]?\s*"# + name + #"\s*$"#] {
                rest = rest.replacingOccurrences(of: muster, with: " ",
                                                 options: [.regularExpression, .caseInsensitive])
            }
        }
        rest = Titel.fassungRegex.stringByReplacingMatches(
            in: rest, range: NSRange(rest.startIndex..., in: rest), withTemplate: "")
        while rest.contains("  ") { rest = rest.replacingOccurrences(of: "  ", with: " ") }
        rest = rest.trimmingCharacters(in: Titel.trenner)
        // „Haare? Hartmann! –“ → Trenner in der Mitte, die übrig geblieben sind
        rest = rest.replacingOccurrences(of: #"\s+[-–|:]\s*$"#, with: "", options: .regularExpression)
        rest = rest.replacingOccurrences(of: #"^\s*[-–|:]\s+"#, with: "", options: .regularExpression)

        if rest.isEmpty {
            rest = folge.map { "Folge \($0)" } ?? titel
        }
        return EpisodenInfo(staffel: staffel, folge: folge, titel: rest)
    }
}

/// Muster und Hilfen für Titel.
enum Titel {
    static let trenner = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "-–—|:,·"))

    /// (mit Untertitel), (OV), (Audiodeskription) …
    static let fassungRegex = try! NSRegularExpression(
        pattern: #"\s*\((?:mit |in |als )?(?:untertitel|ut|ov|omu|original\w*|audiodeskription|hörfassung|gebärdensprache|deutsche fassung|englische fassung|klare sprache|leichte sprache)[^)]*\)"#,
        options: .caseInsensitive)

    private static let zusatzRegex = try! NSRegularExpression(
        pattern: #"^(?:(?:spiel|fernseh|kino|tv-?|kurz|dokumentar|fernsehspiel|liebes|familien|abenteuer|action|horror|kriminal)?film(?:e)?|fernsehspiel|thriller|komödie|tragikomödie|drama|krimi|western|science[- ]fiction|kinohighlight|spielfilm-highlight\w*|mediathek-tipp)\b"#,
        options: .caseInsensitive)

    private static let landJahrRegex = try! NSRegularExpression(
        pattern: #"^[A-Za-zÄÖÜäöüß/ .,-]{2,40}\s(?:19|20)\d{2}$"#)

    /// Ist das angehängte Stück nur ein Zusatz (Genre, Land/Jahr …)?
    static func istZusatz(_ s: String) -> Bool {
        let r = NSRange(s.startIndex..., in: s)
        return zusatzRegex.firstMatch(in: s, range: r) != nil || landJahrRegex.firstMatch(in: s, range: r) != nil
    }

    struct FolgenMuster {
        let regex: NSRegularExpression
        let mitStaffel: Bool
    }

    static let folgenMuster: [FolgenMuster] = [
        // (S01/E26), S01E26, S1 E3
        FolgenMuster(regex: try! NSRegularExpression(pattern: #"\(?\bS(\d{1,2})\s*[/|.]?\s*E(\d{1,3})\b\)?"#, options: .caseInsensitive), mitStaffel: true),
        // Staffel 2, Folge 3
        FolgenMuster(regex: try! NSRegularExpression(pattern: #"\(?\bStaffel\s*(\d{1,2})\s*[,/|-]?\s*(?:Folge|Episode|Teil)\s*(\d{1,3})\b\)?"#, options: .caseInsensitive), mitStaffel: true),
        // Folge 12, Episode 4
        FolgenMuster(regex: try! NSRegularExpression(pattern: #"\(?\b(?:Folge|Episode)\s*(\d{1,3})\b(?:\s*/\s*\d{1,3})?\)?"#, options: .caseInsensitive), mitStaffel: false),
        // (2/6)
        FolgenMuster(regex: try! NSRegularExpression(pattern: #"\((\d{1,3})\s*/\s*\d{1,3}\)"#), mitStaffel: false),
        // (20)
        FolgenMuster(regex: try! NSRegularExpression(pattern: #"\((\d{1,3})\)"#), mitStaffel: false)
    ]
}
