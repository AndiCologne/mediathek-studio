import Foundation
import Observation

/// Lädt die freien IMDb-Daten, baut daraus einen kleinen Index
/// und ordnet die Filme der Mediathek zu.
@MainActor
@Observable
final class ImdbService {
    enum Zustand: Equatable {
        case aus
        case leer
        case laedt(String)
        case bereit
        case fehler(String)
    }

    private(set) var zustand: Zustand = .leer
    private(set) var index: ImdbIndex?
    /// Film-ID → IMDb-Treffer
    private(set) var treffer: [Int: ImdbTitel] = [:]
    private(set) var genres: [String] = []
    /// 0…1 während des Ladens, sonst nil
    private(set) var fortschritt: Double?

    var laedt: Bool {
        if case .laedt = zustand { return true }
        return false
    }

    var stand: Date? { index?.stand }

    nonisolated static let quellen = ["title.ratings.tsv.gz", "title.basics.tsv.gz", "title.akas.tsv.gz"]
    nonisolated static let basis = URL(string: "https://datasets.imdbws.com/")!
    /// Titel mit weniger Stimmen kommen nicht in den Index.
    nonisolated static let mindestStimmen = 250
    /// Die Daten werden einmal pro Woche erneuert.
    nonisolated static let gueltigkeit: TimeInterval = 7 * 86_400

    var aktiv: Bool { UserDefaults.standard.object(forKey: "imdbAktiv") as? Bool ?? true }

    private var ordner: URL {
        let o = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("MediathekStudio/IMDb", isDirectory: true)
        try? FileManager.default.createDirectory(at: o, withIntermediateDirectories: true)
        return o
    }

    /// Index laden oder (wenn nötig) neu erstellen.
    func vorbereiten(erzwingen: Bool = false) async {
        if case .laedt = zustand { return }
        guard aktiv else { zustand = .aus; return }
        let ordner = self.ordner
        let datei = ordner.appendingPathComponent("index.plist")
        do {
            if index == nil, !erzwingen, FileManager.default.fileExists(atPath: datei.path) {
                zustand = .laedt("IMDb-Daten werden gelesen …")
                index = try await Task.detached(priority: .userInitiated) {
                    try PropertyListDecoder().decode(ImdbIndex.self, from: Data(contentsOf: datei))
                }.value
            }

            let veraltet = index.map { Date().timeIntervalSince($0.stand) > Self.gueltigkeit } ?? true
            if erzwingen || veraltet {
                // Anteil der Dateien am Download (nach Größe)
                let anteile = [0.02, 0.30, 0.68]
                var bisher = 0.0
                fortschritt = 0
                for (n, name) in Self.quellen.enumerated() {
                    zustand = .laedt("Bewertungen werden heruntergeladen (\(n + 1) von \(Self.quellen.count)) …")
                    let start = bisher, anteil = anteile[n]
                    let melder = LadeFortschritt { wert in
                        Task { @MainActor in self.fortschritt = (start + anteil * wert) * 0.85 }
                    }
                    let (temp, antwort) = try await URLSession.shared.download(
                        from: Self.basis.appendingPathComponent(name), delegate: melder)
                    bisher += anteil
                    if let http = antwort as? HTTPURLResponse, http.statusCode != 200 {
                        throw URLError(.badServerResponse)
                    }
                    let ziel = ordner.appendingPathComponent(name)
                    try? FileManager.default.removeItem(at: ziel)
                    try FileManager.default.moveItem(at: temp, to: ziel)
                }

                zustand = .laedt("Bewertungen werden aufbereitet …")
                fortschritt = 0.85
                let minimum = Self.mindestStimmen
                let neu = try await Task.detached(priority: .userInitiated) {
                    let idx = try ImdbIndexBauer.bauen(ordner: ordner, mindestStimmen: minimum) { schritt in
                        Task { @MainActor in self.fortschritt = 0.85 + 0.05 * Double(schritt) }
                    }
                    let encoder = PropertyListEncoder()
                    encoder.outputFormat = .binary
                    try encoder.encode(idx).write(to: datei, options: .atomic)
                    // Rohdaten werden nicht mehr gebraucht
                    for name in ImdbService.quellen {
                        try? FileManager.default.removeItem(at: ordner.appendingPathComponent(name))
                    }
                    return idx
                }.value
                index = neu
            }
            genres = index?.genres ?? []
            fortschritt = nil
            zustand = .bereit
        } catch {
            fortschritt = nil
            zustand = index != nil ? .bereit : .fehler(error.localizedDescription)
        }
    }

    /// Ordnet alle Filme zu. Läuft im Hintergrund.
    func zuordnen(filme: [Film]) async {
        guard aktiv, let index, !filme.isEmpty else { treffer = [:]; return }
        let toleranz = UserDefaults.standard.object(forKey: "laufzeitToleranz") as? Int ?? 5
        treffer = await Task.detached(priority: .userInitiated) {
            ImdbZuordnung.zuordnen(filme: filme, index: index, toleranz: toleranz)
        }.value
    }
}

// MARK: - Index bauen

enum ImdbIndexBauer {
    static func bauen(ordner: URL, mindestStimmen: Int,
                      schrittFertig: @escaping @Sendable (Int) -> Void = { _ in }) throws -> ImdbIndex {
        // 1. Bewertungen
        var bewertungen: [Int32: (Float, Int32)] = [:]
        try TSV.zeilen(ordner.appendingPathComponent("title.ratings.tsv.gz")) { f in
            guard f.count >= 3, let id = TSV.ttID(f[0]) else { return }
            let stimmen = TSV.zahl(f[2])
            guard stimmen >= mindestStimmen else { return }
            bewertungen[id] = (Float(TSV.text(f[1])) ?? 0, Int32(clamping: stimmen))
        }

        schrittFertig(1)

        // 2. Grunddaten
        var titel: [ImdbTitel] = []
        var position: [Int32: Int32] = [:]
        var schluessel: [String: [Int32]] = [:]

        func eintragen(_ name: String, _ pos: Int32) {
            let key = ImdbIndex.normalisieren(name)
            guard !key.isEmpty else { return }
            var liste = schluessel[key] ?? []
            if !liste.contains(pos) { liste.append(pos) }
            schluessel[key] = liste
        }

        try TSV.zeilen(ordner.appendingPathComponent("title.basics.tsv.gz")) { f in
            guard f.count >= 9, let id = TSV.ttID(f[0]), let bew = bewertungen[id] else { return }
            let typ: UInt8
            switch TSV.text(f[1]) {
            case "movie": typ = 0
            case "tvMovie": typ = 1
            case "tvSeries": typ = 2
            case "tvMiniSeries": typ = 3
            default: return
            }
            guard TSV.gleich(f[4], "0") else { return }
            let haupt = TSV.text(f[2]), original = TSV.text(f[3])
            let genreText = TSV.text(f[8])
            let pos = Int32(titel.count)
            titel.append(ImdbTitel(
                id: id,
                typ: typ,
                jahr: Int16(clamping: TSV.zahl(f[5])),
                laufzeit: Int16(clamping: TSV.zahl(f[7])),
                wertung: bew.0,
                stimmen: bew.1,
                genres: genreText == "\\N" ? [] : genreText.split(separator: ",").map(String.init),
                titel: haupt
            ))
            position[id] = pos
            eintragen(haupt, pos)
            if original != haupt { eintragen(original, pos) }
        }

        schrittFertig(2)

        // 3. Deutsche Titel
        try TSV.zeilen(ordner.appendingPathComponent("title.akas.tsv.gz")) { f in
            guard f.count >= 5, let id = TSV.ttID(f[0]), let pos = position[id] else { return }
            guard TSV.gleich(f[3], "DE") || TSV.gleich(f[3], "AT") || TSV.gleich(f[4], "de") else { return }
            eintragen(TSV.text(f[2]), pos)
        }

        schrittFertig(3)
        return ImdbIndex(titel: titel, schluessel: schluessel, stand: Date())
    }
}

/// Liest gepackte TSV-Dateien zeilenweise, ohne sie ganz in den Speicher zu laden.
enum TSV {
    typealias Feld = UnsafeBufferPointer<UInt8>

    static func zeilen(_ datei: URL, _ verarbeiten: ([Feld]) throws -> Void) throws {
        let prozess = Process()
        prozess.executableURL = URL(fileURLWithPath: "/usr/bin/gzip")
        prozess.arguments = ["-dc", datei.path]
        let pipe = Pipe()
        prozess.standardOutput = pipe
        prozess.standardError = FileHandle.nullDevice
        try prozess.run()
        defer { prozess.waitUntilExit() }

        let handle = pipe.fileHandleForReading
        var rest: [UInt8] = []
        var felder: [Feld] = []
        felder.reserveCapacity(12)

        while let stueck = try handle.read(upToCount: 1 << 22), !stueck.isEmpty {
            var puffer = rest
            puffer.append(contentsOf: stueck)
            let verbraucht: Int = try puffer.withUnsafeBufferPointer { buf in
                guard let basis = buf.baseAddress else { return 0 }
                let roh = UnsafeRawPointer(basis)
                var start = 0
                while start < buf.count {
                    guard let nl = memchr(roh + start, 0x0A, buf.count - start) else { break }
                    let ende = roh.distance(to: UnsafeRawPointer(nl))
                    teilen(basis + start, ende - start, &felder)
                    try verarbeiten(felder)
                    start = ende + 1
                }
                return start
            }
            rest = Array(puffer[verbraucht...])
        }
        if !rest.isEmpty {
            try rest.withUnsafeBufferPointer { buf in
                guard let basis = buf.baseAddress else { return }
                teilen(basis, buf.count, &felder)
                try verarbeiten(felder)
            }
        }
    }

    private static func teilen(_ p: UnsafePointer<UInt8>, _ n: Int, _ felder: inout [Feld]) {
        felder.removeAll(keepingCapacity: true)
        let roh = UnsafeRawPointer(p)
        var s = 0
        while true {
            if s < n, let tab = memchr(roh + s, 0x09, n - s) {
                let e = roh.distance(to: UnsafeRawPointer(tab))
                felder.append(Feld(start: p + s, count: e - s))
                s = e + 1
            } else {
                felder.append(Feld(start: p + s, count: max(0, n - s)))
                return
            }
        }
    }

    static func ttID(_ b: Feld) -> Int32? {
        guard b.count > 2, b[0] == 0x74, b[1] == 0x74 else { return nil }
        var wert: Int32 = 0
        for i in 2..<b.count {
            let c = b[i]
            guard c >= 0x30, c <= 0x39 else { return nil }
            wert = wert &* 10 &+ Int32(c - 0x30)
        }
        return wert
    }

    static func zahl(_ b: Feld) -> Int {
        var wert = 0
        for c in b {
            guard c >= 0x30, c <= 0x39 else { break }
            wert = wert &* 10 &+ Int(c - 0x30)
        }
        return wert
    }

    static func text(_ b: Feld) -> String { String(decoding: b, as: UTF8.self) }

    static func gleich(_ b: Feld, _ s: String) -> Bool { b.elementsEqual(s.utf8) }
}

// MARK: - Zuordnung

enum ImdbZuordnung {
    /// Diese Genres sind keine „Serien“ im Sinne der App.
    static let keineSerie: Set<String> = ["News", "Talk-Show", "Game-Show", "Reality-TV"]

    static func zuordnen(filme: [Film], index: ImdbIndex, toleranz: Int) -> [Int: ImdbTitel] {
        var ergebnis: [Int: ImdbTitel] = [:]
        var serienCache: [String: ImdbTitel?] = [:]

        for film in filme where film.dauer >= 15 * 60 && !film.istSonderfassung {
            if let t = spielfilm(film, index: index, toleranz: toleranz) {
                ergebnis[film.id] = t
                continue
            }
            guard film.dauer >= 20 * 60 else { continue }
            let serie: ImdbTitel?
            if let gespeichert = serienCache[film.thema] {
                serie = gespeichert
            } else {
                serie = serieZumThema(film.thema, index: index)
                serienCache[film.thema] = serie
            }
            if let serie { ergebnis[film.id] = serie }
        }
        return ergebnis
    }

    private static func spielfilm(_ film: Film, index: ImdbIndex, toleranz: Int) -> ImdbTitel? {
        guard film.dauer >= 45 * 60 else { return nil }
        let varianten = Set([film.titel, film.bereinigterTitel, film.anzeigeTitel].map(ImdbIndex.normalisieren))
        var gesehen = Set<Int32>()
        var kandidaten: [ImdbTitel] = []
        for v in varianten {
            for p in index.schluessel[v] ?? [] where gesehen.insert(p).inserted {
                let t = index.titel[Int(p)]
                if !t.istSerie { kandidaten.append(t) }
            }
        }
        guard !kandidaten.isEmpty else { return nil }

        let minuten = Double(film.dauer) / 60
        let tol = Double(toleranz)
        let passend = kandidaten.filter { k in
            guard k.laufzeit > 0 else { return kandidaten.count == 1 }
            let soll = Double(k.laufzeit)
            // TV-Fassungen laufen oft etwa 4 % schneller
            return minuten >= soll * 0.96 - tol && minuten <= soll + tol
        }
        guard !passend.isEmpty else { return nil }
        let jahre = film.jahreInBeschreibung
        return passend.max { punkte($0, jahre) < punkte($1, jahre) }
    }

    private static func punkte(_ k: ImdbTitel, _ jahre: Set<Int>) -> Int64 {
        let j = Int(k.jahr)
        let jahrPasst = jahre.contains(j) || jahre.contains(j - 1) || jahre.contains(j + 1)
        return (jahrPasst ? 1_000_000_000 : 0) + Int64(k.stimmen)
    }

    private static func serieZumThema(_ thema: String, index: ImdbIndex) -> ImdbTitel? {
        let key = ImdbIndex.normalisieren(thema)
        guard !key.isEmpty else { return nil }
        return (index.schluessel[key] ?? [])
            .map { index.titel[Int($0)] }
            .filter { $0.istSerie && keineSerie.isDisjoint(with: $0.genres) }
            .max { $0.stimmen < $1.stimmen }
    }
}

/// Meldet den Fortschritt eines Downloads (gedrosselt auf ganze Prozent).
final class LadeFortschritt: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let melden: @Sendable (Double) -> Void
    private var zuletzt = -1

    init(_ melden: @escaping @Sendable (Double) -> Void) {
        self.melden = melden
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didWriteData bytesWritten: Int64, totalBytesWritten: Int64,
                    totalBytesExpectedToWrite: Int64) {
        guard totalBytesExpectedToWrite > 0 else { return }
        let prozent = Int(totalBytesWritten * 100 / totalBytesExpectedToWrite)
        guard prozent != zuletzt else { return }
        zuletzt = prozent
        melden(Double(prozent) / 100)
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didFinishDownloadingTo location: URL) {}
}
