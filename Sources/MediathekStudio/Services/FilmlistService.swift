import Foundation
import Compression
import Observation

/// Lädt die MediathekView-Filmliste, entpackt sie und hält die Filme bereit.
@MainActor
@Observable
final class FilmlistService {
    enum Zustand: Equatable {
        case leer
        case laedt(String)
        case bereit
        case fehler(String)
    }

    private(set) var filme: [Film] = []
    private(set) var zustand: Zustand = .leer
    private(set) var stand: Date?
    /// Alle Sender, die in der Liste vorkommen (sortiert).
    private(set) var senderListe: [String] = []

    static let listenURL = URL(string: "https://liste.mediathekview.de/Filmliste-akt.xz")!
    /// Nach dieser Zeit wird die Liste neu geladen.
    static let gueltigkeit: TimeInterval = 3 * 3600

    private var cacheDatei: URL {
        let ordner = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("MediathekStudio", isDirectory: true)
        try? FileManager.default.createDirectory(at: ordner, withIntermediateDirectories: true)
        return ordner.appendingPathComponent("Filmliste-akt.xz")
    }

    /// Lädt aus dem Cache oder aus dem Netz.
    func laden(erzwingen: Bool = false) async {
        if case .laedt = zustand { return }
        do {
            let datei = cacheDatei
            let attribute = try? FileManager.default.attributesOfItem(atPath: datei.path)
            let geaendert = attribute?[.modificationDate] as? Date
            let veraltet = geaendert.map { Date().timeIntervalSince($0) > Self.gueltigkeit } ?? true

            if erzwingen || veraltet {
                zustand = .laedt("Filmliste wird heruntergeladen …")
                let (temp, antwort) = try await URLSession.shared.download(from: Self.listenURL)
                if let http = antwort as? HTTPURLResponse, http.statusCode != 200 {
                    throw URLError(.badServerResponse)
                }
                try? FileManager.default.removeItem(at: datei)
                try FileManager.default.moveItem(at: temp, to: datei)
            }

            zustand = .laedt("Filmliste wird gelesen …")
            let ergebnis = try await Task.detached(priority: .userInitiated) {
                let gepackt = try Data(contentsOf: datei)
                let json = try Self.entpacken(gepackt)
                return try FilmlistParser.parse(json)
            }.value

            filme = ergebnis
            senderListe = Array(Set(ergebnis.map(\.sender))).sorted {
                $0.localizedStandardCompare($1) == .orderedAscending
            }
            stand = (try? FileManager.default.attributesOfItem(atPath: datei.path))?[.modificationDate] as? Date
            zustand = .bereit
        } catch {
            zustand = .fehler(error.localizedDescription)
        }
    }

    /// Entpackt xz-Daten mit dem Compression-Framework von macOS.
    nonisolated static func entpacken(_ daten: Data) throws -> Data {
        var ausgabe = Data()
        ausgabe.reserveCapacity(daten.count * 8)
        let filter = try OutputFilter(.decompress, using: .lzma) { teil in
            if let teil { ausgabe.append(teil) }
        }
        let stueck = 1 << 20
        var pos = 0
        while pos < daten.count {
            let ende = min(pos + stueck, daten.count)
            try filter.write(daten.subdata(in: pos..<ende))
            pos = ende
        }
        try filter.finalize()
        return ausgabe
    }
}
