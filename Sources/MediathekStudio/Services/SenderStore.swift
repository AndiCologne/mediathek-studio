import Foundation
import Observation

/// Merkt sich, welche Sender der Nutzer ausgeblendet hat.
/// Ausgeblendete Sender stehen in der Seitenleiste unten unter „Ausgeblendet“
/// und erscheinen nicht in Spielfilme, Serien und Alle Sendungen.
@MainActor
@Observable
final class SenderStore {
    private(set) var ausgeblendet: Set<String>
    private let schluessel = "ausgeblendeteSender"

    init() {
        ausgeblendet = Set(UserDefaults.standard.stringArray(forKey: schluessel) ?? [])
    }

    func istAusgeblendet(_ sender: String) -> Bool { ausgeblendet.contains(sender) }

    func setzen(_ sender: String, sichtbar: Bool) {
        if sichtbar { ausgeblendet.remove(sender) } else { ausgeblendet.insert(sender) }
        UserDefaults.standard.set(ausgeblendet.sorted(), forKey: schluessel)
    }

    func alleEinblenden() {
        ausgeblendet = []
        UserDefaults.standard.set([String](), forKey: schluessel)
    }
}
