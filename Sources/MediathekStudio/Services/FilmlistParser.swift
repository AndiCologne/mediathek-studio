import Foundation

/// Liest das JSON der MediathekView-Filmliste.
///
/// Die Liste ist kein normales JSON-Objekt: jeder Film steht in einem eigenen
/// Schlüssel "X" (der Schlüssel wiederholt sich). Leere Felder für Sender und
/// Thema bedeuten "wie beim vorigen Film". Deshalb ein eigener, schneller Parser.
struct FilmlistParser {
    enum Fehler: LocalizedError {
        case ungueltigesFormat(String)
        var errorDescription: String? {
            switch self { case .ungueltigesFormat(let s): return "Filmliste unlesbar: \(s)" }
        }
    }

    static func parse(_ data: Data) throws -> [Film] {
        try data.withUnsafeBytes { raw -> [Film] in
            guard let base = raw.bindMemory(to: UInt8.self).baseAddress else { return [] }
            var p = Parser(bytes: base, count: raw.count)
            return try p.filme()
        }
    }

    private struct Parser {
        let bytes: UnsafePointer<UInt8>
        let count: Int
        var i = 0

        init(bytes: UnsafePointer<UInt8>, count: Int) {
            self.bytes = bytes
            self.count = count
        }

        // "X":[
        private static let marke: [UInt8] = Array("\"X\":[".utf8)

        mutating func filme() throws -> [Film] {
            guard let start = finde(Parser.marke, ab: 0) else {
                throw Fehler.ungueltigesFormat("keine Filmeinträge gefunden")
            }
            i = start
            var filme: [Film] = []
            filme.reserveCapacity(700_000)
            var letzterSender = "", letztesThema = ""
            var felder: [String] = []
            felder.reserveCapacity(20)

            while true {
                // Hier steht i auf "X":[
                i += Parser.marke.count
                felder.removeAll(keepingCapacity: true)
                try leseArray(into: &felder)
                if felder.count >= 16 {
                    var sender = felder[0], thema = felder[1]
                    if sender.isEmpty { sender = letzterSender } else { letzterSender = sender }
                    if thema.isEmpty { thema = letztesThema } else { letztesThema = thema }
                    filme.append(Self.baueFilm(id: filme.count, felder: felder, sender: sender, thema: thema))
                }
                ueberspringeLeer()
                guard i < count, bytes[i] == UInt8(ascii: ",") else { break }
                i += 1
                ueberspringeLeer()
                guard passt(Parser.marke, an: i) else { break }
            }
            return filme
        }

        // MARK: Bausteine

        private func passt(_ muster: [UInt8], an pos: Int) -> Bool {
            guard pos + muster.count <= count else { return false }
            for k in 0..<muster.count where bytes[pos + k] != muster[k] { return false }
            return true
        }

        private func finde(_ muster: [UInt8], ab: Int) -> Int? {
            var pos = ab
            while pos + muster.count <= count {
                if bytes[pos] == muster[0] && passt(muster, an: pos) { return pos }
                pos += 1
            }
            return nil
        }

        private mutating func ueberspringeLeer() {
            while i < count {
                switch bytes[i] {
                case 0x20, 0x09, 0x0A, 0x0D: i += 1
                default: return
                }
            }
        }

        /// Liest Strings bis zur schließenden ] (i steht direkt hinter [).
        private mutating func leseArray(into felder: inout [String]) throws {
            ueberspringeLeer()
            if i < count && bytes[i] == UInt8(ascii: "]") { i += 1; return }
            while i < count {
                ueberspringeLeer()
                felder.append(try leseString())
                ueberspringeLeer()
                guard i < count else { break }
                if bytes[i] == UInt8(ascii: ",") { i += 1; continue }
                if bytes[i] == UInt8(ascii: "]") { i += 1; return }
                throw Fehler.ungueltigesFormat("unerwartetes Zeichen bei Byte \(i)")
            }
            throw Fehler.ungueltigesFormat("Liste endet unerwartet")
        }

        private mutating func leseString() throws -> String {
            guard i < count, bytes[i] == UInt8(ascii: "\"") else {
                throw Fehler.ungueltigesFormat("Text erwartet bei Byte \(i)")
            }
            i += 1
            let anfang = i
            // Schneller Weg: kein Backslash
            while i < count {
                let b = bytes[i]
                if b == UInt8(ascii: "\"") {
                    let s = String(decoding: UnsafeBufferPointer(start: bytes + anfang, count: i - anfang), as: UTF8.self)
                    i += 1
                    return s
                }
                if b == UInt8(ascii: "\\") { break }
                i += 1
            }
            // Langsamer Weg mit Escape-Zeichen
            var puffer = [UInt8](UnsafeBufferPointer(start: bytes + anfang, count: i - anfang))
            while i < count {
                let b = bytes[i]
                if b == UInt8(ascii: "\"") { i += 1; return String(decoding: puffer, as: UTF8.self) }
                if b == UInt8(ascii: "\\"), i + 1 < count {
                    let e = bytes[i + 1]
                    i += 2
                    switch e {
                    case UInt8(ascii: "n"): puffer.append(0x0A)
                    case UInt8(ascii: "t"): puffer.append(0x09)
                    case UInt8(ascii: "r"): puffer.append(0x0D)
                    case UInt8(ascii: "b"): puffer.append(0x08)
                    case UInt8(ascii: "f"): puffer.append(0x0C)
                    case UInt8(ascii: "u"):
                        var code = leseHex4()
                        if (0xD800...0xDBFF).contains(code), i + 1 < count,
                           bytes[i] == UInt8(ascii: "\\"), bytes[i + 1] == UInt8(ascii: "u") {
                            i += 2
                            let tief = leseHex4()
                            code = 0x10000 + ((code - 0xD800) << 10) + (tief - 0xDC00)
                        }
                        if let skalar = Unicode.Scalar(code) {
                            puffer.append(contentsOf: Array(String(Character(skalar)).utf8))
                        }
                    default: puffer.append(e) // \" \\ \/
                    }
                    continue
                }
                puffer.append(b)
                i += 1
            }
            throw Fehler.ungueltigesFormat("Text endet unerwartet")
        }

        private mutating func leseHex4() -> UInt32 {
            var wert: UInt32 = 0
            for _ in 0..<4 where i < count {
                let b = bytes[i]
                let ziffer: UInt32
                switch b {
                case 0x30...0x39: ziffer = UInt32(b - 0x30)
                case 0x41...0x46: ziffer = UInt32(b - 0x41 + 10)
                case 0x61...0x66: ziffer = UInt32(b - 0x61 + 10)
                default: ziffer = 0
                }
                wert = wert * 16 + ziffer
                i += 1
            }
            return wert
        }

        // MARK: Film zusammensetzen

        /// "123|endung" → die ersten 123 Zeichen der Basis-URL + endung
        private static func zusammensetzen(_ teil: String, basis: String) -> String? {
            guard !teil.isEmpty else { return nil }
            guard let strich = teil.firstIndex(of: "|"),
                  let laenge = Int(teil[..<strich]) else { return teil }
            let rest = teil[teil.index(after: strich)...]
            let b = Array(basis.utf8)
            guard laenge <= b.count else { return nil }
            return String(decoding: b[0..<laenge], as: UTF8.self) + rest
        }

        private static func sekunden(_ hms: String) -> Int {
            let t = hms.split(separator: ":").compactMap { Int($0) }
            guard t.count == 3 else { return 0 }
            return t[0] * 3600 + t[1] * 60 + t[2]
        }

        private static let datumsFormat: DateFormatter = {
            let f = DateFormatter()
            f.locale = Locale(identifier: "de_DE")
            f.timeZone = TimeZone(identifier: "Europe/Berlin")
            f.dateFormat = "dd.MM.yyyy"
            return f
        }()

        static func baueFilm(id: Int, felder f: [String], sender: String, thema: String) -> Film {
            let url = f[8]
            var datum: Date? = nil
            if f.count > 16, let sek = TimeInterval(f[16]), sek > 0 {
                datum = Date(timeIntervalSince1970: sek)
            } else if !f[3].isEmpty {
                datum = datumsFormat.date(from: f[3])
            }
            return Film(
                id: id,
                sender: sender,
                thema: thema,
                titel: f[2],
                datum: datum,
                dauer: sekunden(f[5]),
                groesseMB: Int(f[6]) ?? 0,
                beschreibung: f[7],
                url: url,
                urlHD: zusammensetzen(f[14], basis: url),
                urlKlein: zusammensetzen(f[12], basis: url),
                website: f[9],
                untertitel: f[10].isEmpty ? nil : f[10],
                geo: f.count > 18 ? f[18] : "",
                istNeu: f.count > 19 ? f[19] == "true" : false
            )
        }
    }
}
