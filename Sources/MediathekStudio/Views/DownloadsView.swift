import SwiftUI

struct DownloadsView: View {
    @Environment(DownloadManager.self) private var downloads
    @AppStorage("zielordner") private var zielordner = ""

    var body: some View {
        Group {
            if downloads.auftraege.isEmpty {
                ContentUnavailableView("Keine Downloads",
                                       systemImage: "arrow.down.circle",
                                       description: Text("Wähle einen Film und klicke auf „Laden“ – oder doppelklicke ihn in der Liste."))
            } else {
                List {
                    ForEach(downloads.auftraege.reversed()) { a in
                        DownloadZeile(auftrag: a)
                    }
                }
                .listStyle(.inset)
            }
        }
        .navigationTitle("Downloads")
        .navigationSubtitle(zielordner.isEmpty ? "Kein Zielordner gewählt" : zielordner)
        .toolbar {
            ToolbarItem {
                Button("Erledigte entfernen") { downloads.erledigteEntfernen() }
                    .disabled(!downloads.auftraege.contains { !$0.status.offen })
            }
        }
    }
}

private struct DownloadZeile: View {
    let auftrag: DownloadManager.Auftrag
    @Environment(DownloadManager.self) private var downloads

    var body: some View {
        HStack(spacing: 12) {
            PosterView(titel: Ablage.posterTitel(film: auftrag.film, imdb: auftrag.imdb),
                       unterzeile: "")
                .frame(width: 36, height: 54)
                .clipShape(RoundedRectangle(cornerRadius: 4))

            VStack(alignment: .leading, spacing: 4) {
                Text(Ablage.name(film: auftrag.film, imdb: auftrag.imdb)).lineLimit(1)
                switch auftrag.status {
                case .laeuft(let p):
                    ProgressView(value: p).progressViewStyle(.linear)
                    Text(auftrag.status.text).font(.caption).foregroundStyle(.secondary)
                case .fehler(let t):
                    Text(t).font(.caption).foregroundStyle(.red).lineLimit(3).textSelection(.enabled)
                default:
                    Text(auftrag.status.text).font(.caption).foregroundStyle(.secondary)
                }
            }

            Spacer()

            switch auftrag.status {
            case .wartet, .vorbereiten, .laeuft, .metadaten:
                Button { downloads.abbrechen(auftrag.id) } label: {
                    Image(systemName: "xmark.circle.fill")
                }
                .buttonStyle(.borderless)
                .help("Abbrechen")
            case .fertig:
                Button { downloads.imFinderZeigen(auftrag.id) } label: {
                    Image(systemName: "magnifyingglass.circle.fill")
                }
                .buttonStyle(.borderless)
                .help("Im Finder zeigen")
            case .fehler, .abgebrochen:
                Button { downloads.erneut(auftrag.id) } label: {
                    Image(systemName: "arrow.clockwise.circle.fill")
                }
                .buttonStyle(.borderless)
                .help("Erneut versuchen")
            }
        }
        .font(.body)
        .imageScale(.large)
        .padding(.vertical, 4)
        .contextMenu {
            if !auftrag.status.offen {
                Button("Aus der Liste entfernen") { downloads.entfernen(auftrag.id) }
            }
        }
    }
}
