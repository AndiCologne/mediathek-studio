import Foundation
import Observation

/// Speichert eigene Filter dauerhaft.
@MainActor
@Observable
final class FilterStore {
    private(set) var filter: [GespeicherterFilter] = []
    private let schluessel = "gespeicherteFilter"

    init() {
        if let daten = UserDefaults.standard.data(forKey: schluessel),
           let liste = try? JSONDecoder().decode([GespeicherterFilter].self, from: daten) {
            filter = liste
        }
    }

    func eintrag(_ id: UUID) -> GespeicherterFilter? { filter.first { $0.id == id } }

    @discardableResult
    func speichern(name: String, filter neu: FilmFilter) -> GespeicherterFilter {
        let eintrag = GespeicherterFilter(name: name, filter: neu)
        filter.append(eintrag)
        sichern()
        return eintrag
    }

    func aktualisieren(_ id: UUID, filter neu: FilmFilter) {
        guard let i = filter.firstIndex(where: { $0.id == id }) else { return }
        filter[i].filter = neu
        sichern()
    }

    func umbenennen(_ id: UUID, in name: String) {
        guard let i = filter.firstIndex(where: { $0.id == id }) else { return }
        filter[i].name = name
        sichern()
    }

    func loeschen(_ id: UUID) {
        filter.removeAll { $0.id == id }
        sichern()
    }

    private func sichern() {
        if let daten = try? JSONEncoder().encode(filter) {
            UserDefaults.standard.set(daten, forKey: schluessel)
        }
    }
}
