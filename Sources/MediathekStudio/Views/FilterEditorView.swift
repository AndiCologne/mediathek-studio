import SwiftUI

/// Alle Filter an einem Ort. Wird als Blatt (Sheet) geöffnet.
struct FilterEditorView: View {
    @Binding var filter: FilmFilter
    /// Gesetzt, wenn gerade ein gespeicherter Filter bearbeitet wird.
    let gespeicherterFilter: GespeicherterFilter?
    let onSpeichern: (String) -> Void
    let onAktualisieren: () -> Void

    @Environment(FilmlistService.self) private var filmliste
    @Environment(ImdbService.self) private var imdb
    @Environment(\.dismiss) private var dismiss

    @State private var namenFragen = false
    @State private var name = ""

    private let stimmenStufen = [0, 1_000, 5_000, 25_000, 100_000]

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section("Inhalt") {
                    Picker("Zeigen", selection: $filter.art) {
                        ForEach(InhaltsArt.allCases) { Text($0.titel).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }

                Section("Sender") {
                    senderAuswahl
                }

                Section("Fassung und Länge") {
                    Picker("Sprache", selection: $filter.sprache) {
                        ForEach(SprachFilter.allCases) { Text($0.titel).tag($0) }
                    }
                    .pickerStyle(.segmented)

                    Stepper(value: $filter.mindestMinuten, in: 0...300, step: 10) {
                        LabeledContent("Mindestens", value: filter.mindestMinuten == 0 ? "beliebig" : "\(filter.mindestMinuten) min")
                    }
                    Stepper(value: $filter.hoechstMinuten, in: 0...300, step: 10) {
                        LabeledContent("Höchstens", value: filter.hoechstMinuten == 0 ? "beliebig" : "\(filter.hoechstMinuten) min")
                    }
                    Picker("Gesendet", selection: $filter.zeitraum) {
                        ForEach(Zeitraum.allCases) { Text($0.titel).tag($0) }
                    }
                    Toggle("Hörfassungen, Gebärdensprache und Trailer ausblenden", isOn: $filter.sonderfassungenAusblenden)
                }

                Section {
                    LabeledContent("Mindestbewertung") {
                        HStack {
                            Slider(value: $filter.imdbMindestWertung, in: 0...9, step: 0.5)
                                .frame(maxWidth: 220)
                            Text(filter.imdbMindestWertung == 0 ? "egal" : String(format: "ab %.1f", filter.imdbMindestWertung))
                                .monospacedDigit()
                                .frame(width: 52, alignment: .trailing)
                        }
                    }
                    Picker("Mindestens Stimmen", selection: $filter.imdbMindestStimmen) {
                        ForEach(stimmenStufen, id: \.self) { s in
                            Text(s == 0 ? "egal" : s.formatted()).tag(s)
                        }
                    }
                    Toggle("Nur Sendungen mit IMDb-Eintrag", isOn: $filter.nurMitImdb)
                    genreAuswahl
                } header: {
                    Text("IMDb")
                } footer: {
                    if imdb.index == nil {
                        Text(imdbHinweis).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            .formStyle(.grouped)

            Divider()

            HStack {
                Button("Zurücksetzen") { filter = FilmFilter() }
                    .disabled(!filter.istAktiv)
                Spacer()
                if let gespeicherterFilter {
                    Button("„\(gespeicherterFilter.name)“ aktualisieren") {
                        onAktualisieren()
                        dismiss()
                    }
                    .disabled(gespeicherterFilter.filter == filter)
                }
                Button("Als neuen Filter speichern …") {
                    name = ""
                    namenFragen = true
                }
                Button("Fertig") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
            .padding(14)
        }
        .frame(width: 560, height: 640)
        .alert("Filter speichern", isPresented: $namenFragen) {
            TextField("Name, z. B. „Gute Krimis“", text: $name)
            Button("Speichern") {
                let n = name.trimmingCharacters(in: .whitespaces)
                if !n.isEmpty { onSpeichern(n); dismiss() }
            }
            Button("Abbrechen", role: .cancel) {}
        } message: {
            Text("Der Filter erscheint danach in der Seitenleiste unter „Meine Filter“.")
        }
    }

    private var imdbHinweis: String {
        switch imdb.zustand {
        case .aus: return "IMDb-Daten sind in den Einstellungen ausgeschaltet."
        case .laedt: return "IMDb-Daten werden gerade vorbereitet. Die Filter greifen, sobald sie fertig sind."
        case .fehler(let t): return "IMDb-Daten nicht verfügbar: \(t)"
        default: return ""
        }
    }

    // MARK: Sender

    private var senderAuswahl: some View {
        let alle = filmliste.senderListe
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(filter.sender.isEmpty ? "Alle Sender" : "\(filter.sender.count) von \(alle.count) Sendern")
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Alle") { filter.sender = [] }
                    .buttonStyle(.link)
                    .disabled(filter.sender.isEmpty)
                Button("Nur ARD & ZDF") {
                    filter.sender = Set(alle.filter {
                        let g = SenderGruppe.gruppe(fuer: $0)
                        return g == .ard || g == .zdf || g == .dritte
                    })
                }
                .buttonStyle(.link)
            }
            ForEach(SenderGruppe.allCases) { gruppe in
                let liste = alle.filter { SenderGruppe.gruppe(fuer: $0) == gruppe }
                if !liste.isEmpty {
                    Text(gruppe.rawValue).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    Fliesslayout(abstand: 6) {
                        ForEach(liste, id: \.self) { s in
                            Chip(titel: s, aktiv: filter.sender.isEmpty || filter.sender.contains(s)) {
                                senderUmschalten(s, alle: alle)
                            }
                        }
                    }
                }
            }
        }
    }

    /// Leere Auswahl heißt „alle“. Ein Klick nimmt den Sender heraus bzw. wieder hinein.
    private func senderUmschalten(_ s: String, alle: [String]) {
        var auswahl = filter.sender.isEmpty ? Set(alle) : filter.sender
        if auswahl.contains(s) {
            guard auswahl.count > 1 else { return }   // mindestens ein Sender bleibt
            auswahl.remove(s)
        } else {
            auswahl.insert(s)
        }
        filter.sender = auswahl.count == alle.count ? [] : auswahl
    }

    // MARK: Genres

    @ViewBuilder
    private var genreAuswahl: some View {
        if !imdb.genres.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Genres")
                    Spacer()
                    Text(filter.genres.isEmpty ? "alle" : "\(filter.genres.count) ausgewählt")
                        .foregroundStyle(.secondary)
                }
                Fliesslayout(abstand: 6) {
                    ForEach(imdb.genres.filter { !["Adult", "News", "Talk-Show", "Game-Show", "Reality-TV", "Short"].contains($0) }, id: \.self) { g in
                        Chip(titel: ImdbGenre.deutsch(g), aktiv: filter.genres.contains(g)) {
                            if filter.genres.contains(g) { filter.genres.remove(g) } else { filter.genres.insert(g) }
                        }
                    }
                }
            }
        }
    }
}

/// Auswählbares Kästchen.
struct Chip: View {
    let titel: String
    let aktiv: Bool
    let aktion: () -> Void

    var body: some View {
        Button(action: aktion) {
            Text(titel)
                .font(.callout)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(aktiv ? AnyShapeStyle(.tint) : AnyShapeStyle(.quaternary), in: Capsule())
                .foregroundStyle(aktiv ? .white : .primary)
        }
        .buttonStyle(.plain)
    }
}

/// Einfaches Fließlayout: Elemente nebeneinander, bei Bedarf Umbruch.
struct Fliesslayout: Layout {
    var abstand: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let breite = proposal.width ?? 400
        var x: CGFloat = 0, y: CGFloat = 0, zeile: CGFloat = 0, maxX: CGFloat = 0
        for s in subviews {
            let g = s.sizeThatFits(.unspecified)
            if x > 0 && x + g.width > breite { x = 0; y += zeile + abstand; zeile = 0 }
            x += g.width + abstand
            maxX = max(maxX, x - abstand)
            zeile = max(zeile, g.height)
        }
        return CGSize(width: proposal.width ?? maxX, height: y + zeile)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, zeile: CGFloat = 0
        for s in subviews {
            let g = s.sizeThatFits(.unspecified)
            if x > bounds.minX && x + g.width > bounds.maxX { x = bounds.minX; y += zeile + abstand; zeile = 0 }
            s.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(g))
            x += g.width + abstand
            zeile = max(zeile, g.height)
        }
    }
}
