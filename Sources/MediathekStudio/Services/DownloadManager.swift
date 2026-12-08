import Foundation
import AppKit
import Observation

/// Warteschlange: herunterladen, umwandeln, Metadaten schreiben – ein Film nach dem anderen.
@MainActor
@Observable
final class DownloadManager {
    enum Status: Equatable {
        case wartet
        case vorbereiten
        case laeuft(Double)
        case metadaten
        case fertig(vorhanden: Bool)
        case fehler(String)
        case abgebrochen

        var offen: Bool {
            switch self {
            case .wartet, .vorbereiten, .laeuft, .metadaten: return true
            default: return false
            }
        }

        var text: String {
            switch self {
            case .wartet: return "Wartet"
            case .vorbereiten: return "Quelle wird geprüft …"
            case .laeuft(let p): return "Wird geladen und umgewandelt – \(Int(p * 100)) %"
            case .metadaten: return "Poster und Infos werden gespeichert …"
            case .fertig(let vorhanden): return vorhanden ? "War schon vorhanden" : "Fertig"
            case .fehler(let t): return t
            case .abgebrochen: return "Abgebrochen"
            }
        }
    }

    struct Auftrag: Identifiable, Equatable {
        let id = UUID()
        let film: Film
        let imdb: ImdbTitel?
        var status: Status = .wartet
        var ziel: URL?
        var ueberschreiben = false
    }

    private(set) var auftraege: [Auftrag] = []
    private var arbeitet = false
    private var prozess: Process?
    private var aktuelleID: UUID?
    private var abbruchID: UUID?

    var anzahlOffen: Int { auftraege.filter { $0.status.offen }.count }

    var gesamtFortschritt: Double? {
        guard let id = aktuelleID, let a = auftraege.first(where: { $0.id == id }),
              case .laeuft(let p) = a.status else { return nil }
        return p
    }

    func istInWarteschlange(_ filmID: Int) -> Bool {
        auftraege.contains { $0.film.id == filmID && $0.status.offen }
    }

    // MARK: Bedienung

    /// Hinweis für den Nutzer (z. B. doppelter Download). Die Oberfläche zeigt ihn als Meldung.
    var hinweis: Hinweis?

    struct Hinweis: Identifiable {
        let id = UUID()
        let titel: String
        let text: String
        /// Filme, die trotzdem erneut geladen werden können
        var erneut: [FilmZeile] = []
    }

    func istFertig(_ filmID: Int) -> Bool {
        auftraege.contains { a in
            guard a.film.id == filmID, case .fertig = a.status else { return false }
            return true
        }
    }

    func hinzufuegen(_ zeilen: [FilmZeile]) {
        var laufend: [String] = []
        var fertig: [FilmZeile] = []
        for z in zeilen {
            if istInWarteschlange(z.film.id) {
                laufend.append(z.film.titel)
            } else if istFertig(z.film.id) {
                fertig.append(z)
            } else {
                auftraege.append(Auftrag(film: z.film, imdb: z.imdb))
            }
        }
        starten()

        if !laufend.isEmpty {
            hinweis = Hinweis(
                titel: laufend.count == 1 ? "Wird bereits heruntergeladen" : "Werden bereits heruntergeladen",
                text: laufend.count == 1
                    ? "„\(laufend[0])“ ist schon in der Warteschlange."
                    : "\(laufend.count) der Filme sind schon in der Warteschlange."
            )
        } else if !fertig.isEmpty {
            hinweis = Hinweis(
                titel: "Schon heruntergeladen",
                text: fertig.count == 1
                    ? "„\(fertig[0].film.titel)“ wurde bereits geladen. Erneut laden?"
                    : "\(fertig.count) der Filme wurden bereits geladen. Erneut laden?",
                erneut: fertig
            )
        }
    }

    /// Lädt Filme ein zweites Mal (nach Rückfrage).
    func erneutHinzufuegen(_ zeilen: [FilmZeile]) {
        for z in zeilen { auftraege.append(Auftrag(film: z.film, imdb: z.imdb, ueberschreiben: true)) }
        starten()
    }

    func abbrechen(_ id: UUID) {
        if id == aktuelleID {
            abbruchID = id
            prozess?.terminate()
        } else {
            setze(id, .abgebrochen)
        }
    }

    func erneut(_ id: UUID) {
        setze(id, .wartet)
        starten()
    }

    func entfernen(_ id: UUID) {
        guard id != aktuelleID else { return }
        auftraege.removeAll { $0.id == id }
    }

    func erledigteEntfernen() {
        auftraege.removeAll { !$0.status.offen }
    }

    func imFinderZeigen(_ id: UUID) {
        guard let ziel = auftraege.first(where: { $0.id == id })?.ziel else { return }
        NSWorkspace.shared.activateFileViewerSelecting([ziel])
    }

    // MARK: Ablauf

    private func setze(_ id: UUID, _ status: Status) {
        if let i = auftraege.firstIndex(where: { $0.id == id }) { auftraege[i].status = status }
    }

    private func fortschritt(_ id: UUID, _ wert: Double) {
        guard let i = auftraege.firstIndex(where: { $0.id == id }),
              case .laeuft = auftraege[i].status else { return }
        auftraege[i].status = .laeuft(wert)
    }

    private func starten() {
        guard !arbeitet else { return }
        arbeitet = true
        Task {
            while let auftrag = auftraege.first(where: { $0.status == .wartet }) {
                aktuelleID = auftrag.id
                await bearbeiten(auftrag)
                aktuelleID = nil
                prozess = nil
                abbruchID = nil
            }
            arbeitet = false
        }
    }

    private func bearbeiten(_ auftrag: Auftrag) async {
        let id = auftrag.id
        let einstellungen = UserDefaults.standard
        let zielPfad = einstellungen.string(forKey: "zielordner") ?? ""
        guard !zielPfad.isEmpty else {
            setze(id, .fehler("Kein Zielordner gewählt – bitte in den Einstellungen festlegen."))
            return
        }
        let basis = URL(fileURLWithPath: zielPfad, isDirectory: true)
        guard FileManager.default.fileExists(atPath: basis.path) else {
            setze(id, .fehler("Zielordner nicht erreichbar. Ist das Laufwerk verbunden?"))
            return
        }
        let preset = ExportPreset(rawValue: einstellungen.string(forKey: "preset") ?? "") ?? .hevc1080
        let eigenerOrdner = einstellungen.object(forKey: "ordnerJeFilm") as? Bool ?? true
        let metadaten = einstellungen.object(forKey: "metadatenSchreiben") as? Bool ?? true

        let ort = Ablage.ort(film: auftrag.film, imdb: auftrag.imdb, basis: basis, eigenerOrdner: eigenerOrdner)
        let ordner = ort.ordner
        let ziel = ort.video
        let teil = ort.teil
        // Serienordner werden nie gelöscht, nur leere Film- oder Staffelordner
        let leerenOrdnerEntfernen = eigenerOrdner || ort.serienOrdner != nil

        if !auftrag.ueberschreiben && FileManager.default.fileExists(atPath: ziel.path) {
            if let i = auftraege.firstIndex(where: { $0.id == id }) { auftraege[i].ziel = ziel }
            setze(id, .fertig(vorhanden: true))
            return
        }

        do {
            try FileManager.default.createDirectory(at: ordner, withIntermediateDirectories: true)
            setze(id, .vorbereiten)
            let spuren = try await FFmpeg.spurenWaehlen(url: auftrag.film.besteURL)
            if abbruchID == id { throw CancellationError() }

            setze(id, .laeuft(0))
            try await FFmpeg.umwandeln(
                quelle: auftrag.film.besteURL,
                ziel: teil,
                spuren: spuren,
                preset: preset,
                dauer: auftrag.film.dauer,
                prozessGestartet: { p in
                    Task { @MainActor in
                        self.prozess = p
                        if self.abbruchID == id { p.terminate() }
                    }
                },
                fortschritt: { wert in
                    Task { @MainActor in self.fortschritt(id, wert) }
                }
            )

            try? FileManager.default.removeItem(at: ziel)
            try FileManager.default.moveItem(at: teil, to: ziel)
            if let i = auftraege.firstIndex(where: { $0.id == id }) { auftraege[i].ziel = ziel }

            if metadaten {
                setze(id, .metadaten)
                await Ablage.metadatenSchreiben(film: auftrag.film, imdb: auftrag.imdb, ort: ort)
            }
            setze(id, .fertig(vorhanden: false))
        } catch is CancellationError {
            aufraeumen(teil: teil, ordner: ordner, eigenerOrdner: leerenOrdnerEntfernen)
            setze(id, .abgebrochen)
        } catch {
            aufraeumen(teil: teil, ordner: ordner, eigenerOrdner: leerenOrdnerEntfernen)
            setze(id, .fehler(error.localizedDescription))
        }
    }

    /// Halbfertige Datei und leeren Ordner entfernen.
    private func aufraeumen(teil: URL, ordner: URL, eigenerOrdner: Bool) {
        let fm = FileManager.default
        try? fm.removeItem(at: teil)
        if eigenerOrdner, let inhalt = try? fm.contentsOfDirectory(atPath: ordner.path),
           inhalt.filter({ $0 != ".DS_Store" }).isEmpty {
            try? fm.removeItem(at: ordner)
        }
    }
}
