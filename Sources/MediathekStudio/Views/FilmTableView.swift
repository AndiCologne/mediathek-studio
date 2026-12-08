import SwiftUI

struct FilmTableView: View {
    let zeilen: [FilmZeile]
    @Binding var auswahl: Set<FilmZeile.ID>
    @Binding var sortierung: [KeyPathComparator<FilmZeile>]
    @Environment(DownloadManager.self) private var downloads

    var body: some View {
        Table(zeilen, selection: $auswahl, sortOrder: $sortierung) {
            TableColumn("Titel", value: \.titel) { z in
                HStack(spacing: 6) {
                    if downloads.istInWarteschlange(z.film.id) {
                        Image(systemName: "arrow.down.circle")
                            .foregroundStyle(.tint)
                            .help("In der Warteschlange")
                    }
                    VStack(alignment: .leading, spacing: 1) {
                        Text(z.anzeigeTitel).lineLimit(1)
                        HStack(spacing: 4) {
                            Text(z.anzeigeUnterzeile)
                            if !z.alternativen.isEmpty {
                                Text("· \(z.alternativen.count + 1) Quellen")
                                    .help("Auch bei: " + z.alternativen.map(\.sender).joined(separator: ", "))
                            }
                        }
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    }
                }
            }
            .width(min: 220, ideal: 320)

            TableColumn("IMDb", value: \.wertung) { z in
                if let imdb = z.imdb {
                    Text(String(format: "%.1f", imdb.wertung))
                        .monospacedDigit()
                        .foregroundStyle(imdb.wertung >= 7.5 ? .primary : .secondary)
                        .help("\(imdb.titel) (\(imdb.jahr)) · \(imdb.stimmenText) Stimmen")
                } else {
                    Text("–").foregroundStyle(.tertiary)
                }
            }
            .width(min: 40, ideal: 48)

            TableColumn("Sender", value: \.sender) { z in
                Text(z.film.sender).foregroundStyle(.secondary)
            }
            .width(min: 60, ideal: 80)

            TableColumn("Datum", value: \.sortDatum) { z in
                Text(z.film.datum?.formatted(date: .numeric, time: .omitted) ?? "–")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            .width(min: 70, ideal: 85)

            TableColumn("Dauer", value: \.dauer) { z in
                Text(z.film.dauerText).monospacedDigit().foregroundStyle(.secondary)
            }
            .width(min: 55, ideal: 65)
        }
        .contextMenu(forSelectionType: FilmZeile.ID.self) { ids in
            let gewaehlt = zeilen.filter { ids.contains($0.id) }
            Button(gewaehlt.count > 1 ? "\(gewaehlt.count) Filme laden" : "Laden") {
                downloads.hinzufuegen(gewaehlt)
            }
            .disabled(gewaehlt.isEmpty)
            if gewaehlt.count == 1, let imdb = gewaehlt.first?.imdb {
                Link("Auf IMDb öffnen", destination: imdb.url)
            }
            if gewaehlt.count == 1, let z = gewaehlt.first, !z.film.website.isEmpty {
                Button("Sendungsseite öffnen") {
                    Task { await Sendungsseite.oeffnen(z.film, titel: z.istSerie ? z.film.thema : z.film.anzeigeTitel) }
                }
            }
        } primaryAction: { ids in
            downloads.hinzufuegen(zeilen.filter { ids.contains($0.id) })
        }
    }
}
