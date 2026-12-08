import SwiftUI
import AppKit

struct SettingsView: View {
    @Environment(ImdbService.self) private var imdb
    @Environment(FilmlistService.self) private var filmliste

    @AppStorage("zielordner") private var zielordner = ""
    @AppStorage("ordnerJeFilm") private var ordnerJeFilm = true
    @AppStorage("metadatenSchreiben") private var metadatenSchreiben = true
    @AppStorage("vorschaubilder") private var vorschaubilder = true
    @AppStorage("preset") private var preset = ExportPreset.hevc1080.rawValue
    @AppStorage("imdbAktiv") private var imdbAktiv = true
    @AppStorage("laufzeitToleranz") private var laufzeitToleranz = 5
    @AppStorage("omdbSchluessel") private var omdbSchluessel = ""
    @AppStorage("tmdbSchluessel") private var tmdbSchluessel = ""

    var body: some View {
        TabView {
            allgemein.tabItem { Label("Allgemein", systemImage: "gearshape") }
            export.tabItem { Label("Export", systemImage: "film.stack") }
            bewertungen.tabItem { Label("Bewertungen & Poster", systemImage: "star") }
            senderTab.tabItem { Label("Sender", systemImage: "antenna.radiowaves.left.and.right") }
        }
        .frame(width: 580, height: 520)
    }

    // MARK: Allgemein

    private var allgemein: some View {
        Form {
            Section {
                LabeledContent("Zielordner") {
                    HStack {
                        Text(zielordner.isEmpty ? "Nicht gewählt" : zielordner)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .foregroundStyle(zielordner.isEmpty ? .secondary : .primary)
                        Button("Wählen …", action: ordnerWaehlen)
                    }
                }
                Toggle("Jeden Film in einen eigenen Ordner „Titel (Jahr)“", isOn: $ordnerJeFilm)
            } footer: {
                Text("SSD, interne Platte oder NAS – jedes eingebundene Laufwerk ist möglich.")
            }
            Section {
                Toggle("Infos (NFO) und Poster mitspeichern", isOn: $metadatenSchreiben)
                Toggle("Vorschaubild der Sendungsseite verwenden", isOn: $vorschaubilder)
            } footer: {
                Text("Das Vorschaubild kommt von der Mediathek selbst. Ohne Vorschaubild zeichnet die App ein eigenes Poster.")
            }
        }
        .formStyle(.grouped)
    }

    // MARK: Export

    private var export: some View {
        Form {
            Section {
                Picker("Voreinstellung", selection: $preset) {
                    ForEach(ExportPreset.allCases) { Text($0.rawValue).tag($0.rawValue) }
                }
                Text((ExportPreset(rawValue: preset) ?? .hevc1080).beschreibung)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Section("ffmpeg") {
                if let pfad = FFmpeg.pfad("ffmpeg") {
                    LabeledContent("Gefunden", value: pfad.path)
                } else {
                    Label("ffmpeg fehlt. Installiere es im Terminal mit „brew install ffmpeg“.",
                          systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange)
                }
            }
        }
        .formStyle(.grouped)
    }

    // MARK: Bewertungen

    // MARK: Sender

    @Environment(SenderStore.self) private var senderStore

    private var senderTab: some View {
        Form {
            Section {
                Text("Ausgeblendete Sender stehen in der Seitenleiste unten unter „Ausgeblendet“ und erscheinen nicht in Spielfilme, Serien und Alle Sendungen. Tipp: Ein Rechtsklick auf einen Sender in der Seitenleiste geht auch.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Button("Alle einblenden") { senderStore.alleEinblenden() }
                    .disabled(senderStore.ausgeblendet.isEmpty)
            }
            ForEach(SenderGruppe.allCases) { gruppe in
                let liste = filmliste.senderListe.filter { SenderGruppe.gruppe(fuer: $0) == gruppe }
                if !liste.isEmpty {
                    Section(gruppe.rawValue) {
                        ForEach(liste, id: \.self) { name in
                            Toggle(name, isOn: Binding(
                                get: { !senderStore.istAusgeblendet(name) },
                                set: { senderStore.setzen(name, sichtbar: $0) }
                            ))
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    private var bewertungen: some View {
        Form {
            Section {
                Toggle("IMDb-Bewertungen und Genres verwenden", isOn: $imdbAktiv)
                    .onChange(of: imdbAktiv) { _, an in
                        if an { Task { await imdb.vorbereiten() } }
                    }
                LabeledContent("Stand") {
                    HStack {
                        Text(imdbStatus).foregroundStyle(.secondary)
                        Button("Jetzt aktualisieren") {
                            Task {
                                await imdb.vorbereiten(erzwingen: true)
                                await imdb.zuordnen(filme: filmliste.filme)
                            }
                        }
                        .disabled(!imdbAktiv || imdbLaedt)
                    }
                }
                Stepper(value: $laufzeitToleranz, in: 0...20) {
                    LabeledContent("Laufzeit-Toleranz", value: "± \(laufzeitToleranz) min")
                }
            } header: {
                Text("IMDb")
            } footer: {
                Text("Nutzt die freien IMDb-Daten (nur für nicht-kommerzielle Zwecke). Sie werden einmal pro Woche erneuert, der Download ist etwa 700 MB groß.")
            }

            Section {
                SecureField("Eigener TMDB-Schlüssel (optional)", text: $tmdbSchluessel)
                Link("Kostenlosen Schlüssel bei themoviedb.org holen",
                     destination: URL(string: "https://www.themoviedb.org/settings/api")!)
            } header: {
                Text("Kinoposter")
            } footer: {
                Text(EingebauteSchluessel.tmdb.isEmpty
                     ? "Mit einem kostenlosen TMDB-Schlüssel zeigt und speichert die App die Original-Kinoposter und Hintergrundbilder. Diese App nutzt die TMDB-API, ist aber nicht von TMDB unterstützt oder zertifiziert."
                     : "Poster und Hintergrundbilder kommen von TMDB, ein Schlüssel ist bereits eingebaut. Ein eigener Schlüssel ist nur nötig, wenn der eingebaute einmal nicht funktioniert. Diese App nutzt die TMDB-API, ist aber nicht von TMDB unterstützt oder zertifiziert.")
            }

            Section {
                SecureField("OMDb-API-Schlüssel", text: $omdbSchluessel)
                Link("Kostenlosen Schlüssel bei omdbapi.com holen",
                     destination: URL(string: "https://www.omdbapi.com/apikey.aspx")!)
            } header: {
                Text("Rotten Tomatoes und Metacritic (optional)")
            } footer: {
                Text("Mit einem eigenen OMDb-Schlüssel zeigt die App zusätzlich Rotten Tomatoes, Metacritic, Regie und Darsteller – und Poster, falls kein TMDB-Schlüssel eingetragen ist. Der kostenlose Schlüssel reicht für 1.000 Abfragen pro Tag.")
            }
        }
        .formStyle(.grouped)
    }

    private var imdbLaedt: Bool {
        if case .laedt = imdb.zustand { return true }
        return false
    }

    private var imdbStatus: String {
        switch imdb.zustand {
        case .aus: return "ausgeschaltet"
        case .leer: return "noch nicht geladen"
        case .laedt(let t): return t
        case .fehler(let t): return "Fehler: \(t)"
        case .bereit:
            guard let stand = imdb.stand else { return "bereit" }
            return "\(stand.formatted(date: .abbreviated, time: .omitted)) · \(imdb.treffer.count.formatted()) Zuordnungen"
        }
    }

    private func ordnerWaehlen() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Auswählen"
        if panel.runModal() == .OK, let url = panel.url {
            zielordner = url.path
        }
    }
}
