import SwiftUI
import AppKit

struct FilmDetailView: View {
    let zeile: FilmZeile
    @Environment(DownloadManager.self) private var downloads
    @AppStorage("omdbSchluessel") private var omdbSchluessel = ""
    @AppStorage("tmdbSchluessel") private var tmdbSchluessel = ""
    @AppStorage("vorschaubilder") private var vorschaubilder = true

    @State private var vorschau: NSImage?
    @State private var poster: NSImage?
    @State private var hintergrund: NSImage?
    @State private var omdb: OmdbDaten?
    @State private var seite: SeitenPruefer.Ergebnis = .unbekannt

    private var film: Film { zeile.film }
    private var imdb: ImdbTitel? { zeile.imdb }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                kopf

                VStack(alignment: .leading, spacing: 4) {
                    Text(zeile.anzeigeTitel)
                        .font(.title2.weight(.semibold))
                        .textSelection(.enabled)
                    Text(zeile.istSerie ? zeile.anzeigeUnterzeile : film.thema)
                        .foregroundStyle(.secondary)
                }

                bewertungen

                knoepfe

                if seite == .weg {
                    Label("Die Sendungsseite ist nicht mehr online. Das Video lässt sich trotzdem laden.",
                          systemImage: "info.circle")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if !film.beschreibung.isEmpty {
                    Text(film.beschreibung)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 6) {
                    infoZeile("Sender", film.sender)
                    if !zeile.alternativen.isEmpty {
                        infoZeile("Auch bei", zeile.alternativen
                            .map { "\($0.sender) (\($0.datum?.formatted(date: .numeric, time: .omitted) ?? "–"))" }
                            .joined(separator: ", "))
                    }
                    if film.titel != zeile.anzeigeTitel { infoZeile("Originaltitel", film.titel) }
                    infoZeile("Gesendet", film.datum?.formatted(date: .long, time: .shortened) ?? "–")
                    infoZeile("Dauer", film.dauerText)
                    infoZeile("Fassung", film.sprachfassung == .deutsch ? "Deutsch" : "Originalfassung")
                    infoZeile("Qualität", film.urlHD != nil ? "HD verfügbar" : "Standard")
                    if let regie = omdb?.regie { infoZeile("Regie", regie) }
                    if let darsteller = omdb?.darsteller { infoZeile("Darsteller", darsteller) }
                    if let preise = omdb?.auszeichnungen { infoZeile("Auszeichnungen", preise) }
                    if !film.geo.isEmpty { infoZeile("Verfügbar in", film.geo) }
                }
                .font(.callout)

                if poster == nil && imdb != nil && EingebauteSchluessel.tmdb.isEmpty
                    && tmdbSchluessel.isEmpty && omdbSchluessel.isEmpty {
                    Label("Für Original-Kinoposter einen kostenlosen TMDB-Schlüssel in den Einstellungen eintragen.",
                          systemImage: "photo.on.rectangle")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .task(id: film.id) { await nachladen() }
    }

    // MARK: Teile

    /// Titelbild im vollen 16:9-Format, davor das Poster.
    private var kopf: some View {
        let breitbild = hintergrund ?? vorschau
        return Color.clear
            .aspectRatio(16 / 9, contentMode: .fit)
            .frame(maxWidth: .infinity)
            .background {
                if let breitbild {
                    Image(nsImage: breitbild).resizable().scaledToFill()
                } else {
                    LinearGradient(colors: PosterView.farben(fuer: film.titel),
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                }
            }
            .clipped()
            .overlay(LinearGradient(colors: [.clear, .black.opacity(0.45)], startPoint: .center, endPoint: .bottom))
            .overlay(alignment: .bottomLeading) {
                // Poster wächst mit dem Bild, bleibt aber handlich
                GeometryReader { geo in
                    let hoehe = min(220, geo.size.height * 0.62)
                    posterBild
                        .frame(width: hoehe * 2 / 3, height: hoehe)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.white.opacity(0.25)))
                        .shadow(color: .black.opacity(0.4), radius: 10, y: 5)
                        .padding(14)
                        .frame(width: geo.size.width, height: geo.size.height, alignment: .bottomLeading)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    @ViewBuilder
    private var posterBild: some View {
        if let poster {
            Color.clear.overlay { Image(nsImage: poster).resizable().scaledToFill() }.clipped()
        } else {
            PosterView(titel: Ablage.posterTitel(film: film, imdb: imdb),
                       unterzeile: Ablage.posterUnterzeile(film: film, imdb: imdb),
                       hintergrund: vorschau)
        }
    }

    @ViewBuilder
    private var bewertungen: some View {
        if let imdb {
            HStack(spacing: 8) {
                Link(destination: imdb.url) {
                    HStack(spacing: 8) {
                        ImdbLogo(hoehe: 20)
                        HStack(alignment: .firstTextBaseline, spacing: 3) {
                            Text(String(format: "%.1f", imdb.wertung))
                                .font(.title3.weight(.semibold)).monospacedDigit()
                            Text("/10").font(.caption).foregroundStyle(.secondary)
                        }
                        Text(imdb.stimmenText).font(.caption).foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 8))
                }
                .buttonStyle(.plain)
                .help("Auf IMDb öffnen")
                if let rt = omdb?.rottenTomatoes {
                    Abzeichen(titel: "Rotten Tomatoes", wert: rt, farbe: Color(red: 0.98, green: 0.2, blue: 0.1))
                }
                if let mc = omdb?.metacritic {
                    Abzeichen(titel: "Metacritic", wert: mc, farbe: Color(red: 0.4, green: 0.8, blue: 0.2))
                }
            }
            HStack(spacing: 6) {
                Text(imdb.typText)
                if imdb.jahr > 0 { Text("·"); Text(String(imdb.jahr)) }
                if !imdb.genresDeutsch.isEmpty { Text("·"); Text(imdb.genresDeutsch.joined(separator: ", ")) }
            }
            .font(.callout)
            .foregroundStyle(.secondary)
        }
    }

    private var knoepfe: some View {
        HStack(spacing: 10) {
            Button {
                downloads.hinzufuegen([zeile])
            } label: {
                Label("Laden", systemImage: "arrow.down.circle.fill")
            }
            .buttonStyle(.borderedProminent)
            .keyboardShortcut("d", modifiers: [.command])
            .help("Herunterladen und umwandeln (⌘D)")

            seitenKnopf

            if downloads.istInWarteschlange(film.id) {
                Label("In der Warteschlange", systemImage: "clock")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else if downloads.istFertig(film.id) {
                Label("Geladen", systemImage: "checkmark.circle.fill")
                    .font(.callout)
                    .foregroundStyle(.green)
            }
        }
    }

    /// Sendungsseite – oder die Suche beim Sender, wenn es die Seite nicht mehr gibt.
    @ViewBuilder
    private var seitenKnopf: some View {
        switch seite {
        case .weg:
            if let suche = Sendungsseite.suche(fuer: film, titel: zeile.istSerie ? film.thema : film.anzeigeTitel) {
                Button("Bei \(suche.name) suchen") { NSWorkspace.shared.open(suche.url) }
                    .help("Die Sendungsseite gibt es nicht mehr. Das Video lässt sich trotzdem laden.")
            }
        case .online(let url):
            Button("Sendungsseite") { NSWorkspace.shared.open(url) }
        case .unbekannt:
            if let url = URL(string: film.website), !film.website.isEmpty {
                Button("Sendungsseite") { NSWorkspace.shared.open(url) }
            }
        }
    }

    @ViewBuilder
    private func infoZeile(_ name: String, _ wert: String) -> some View {
        GridRow(alignment: .firstTextBaseline) {
            Text(name).foregroundStyle(.secondary).gridColumnAlignment(.trailing)
            Text(wert).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func nachladen() async {
        seite = .unbekannt
        vorschau = nil
        poster = nil
        hintergrund = nil
        omdb = nil

        // Läuft parallel zu den Bildern
        async let seitenStatus = SeitenPruefer.shared.pruefen(film.website)

        if let imdb {
            let bilder = await BilderLader.shared.bilder(fuer: imdb)
            if let url = bilder.poster, let d = await BildCache.shared.daten(url), !Task.isCancelled {
                poster = NSImage(data: d)
            }
            if let url = bilder.hintergrund, let d = await BildCache.shared.daten(url), !Task.isCancelled {
                hintergrund = NSImage(data: d)
            }
        }
        if hintergrund == nil, vorschaubilder,
           let url = await VorschauLader.shared.bildURL(seite: film.website),
           let d = await BildCache.shared.daten(url), !Task.isCancelled {
            vorschau = NSImage(data: d)
        }
        if let imdb, !imdb.istSerie, !omdbSchluessel.isEmpty {
            omdb = await OmdbLader.shared.laden(imdbID: imdb.tconst, schluessel: omdbSchluessel)
        }
        let status = await seitenStatus
        if !Task.isCancelled { seite = status }
    }
}

/// Kleines Bewertungs-Kästchen.
struct Abzeichen: View {
    let titel: String
    let wert: String
    let farbe: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(titel.uppercased())
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(farbe)
            Text(wert).font(.title3.weight(.semibold)).monospacedDigit()
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 8))
    }
}
