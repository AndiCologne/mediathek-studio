import SwiftUI

struct ContentView: View {
    @Environment(FilmlistService.self) private var filmliste
    @Environment(ImdbService.self) private var imdb
    @Environment(FilterStore.self) private var filterStore
    @Environment(DownloadManager.self) private var downloads
    @Environment(SenderStore.self) private var senderStore
    @AppStorage("einrichtungFertig") private var einrichtungFertig = false

    @State private var bereich: Bereich = .spielfilme
    @State private var suchtext = ""
    @State private var filter = FilmFilter()
    @State private var sortierung = [KeyPathComparator(\FilmZeile.sortDatum, order: .reverse)]
    @State private var zeilen: [FilmZeile] = []
    @State private var trefferGesamt = 0
    @State private var auswahl = Set<FilmZeile.ID>()
    @State private var blatt: Blatt?
    @State private var rechnet = false

    enum Blatt: String, Identifiable {
        case filter, willkommen
        var id: String { rawValue }
    }

    /// Mehr Zeilen machen die Tabelle träge und helfen niemandem.
    private let maxZeilen = 3000

    var body: some View {
        NavigationSplitView {
            SidebarView(bereich: $bereich)
                .navigationSplitViewColumnWidth(min: 200, ideal: 230)
        } content: {
            Group {
                if bereich == .downloads {
                    DownloadsView()
                } else {
                    FilmTableView(zeilen: zeilen, auswahl: $auswahl, sortierung: $sortierung)
                        .navigationTitle(titel)
                        .navigationSubtitle(untertitel)
                        .overlay { statusOverlay }
                        .safeAreaInset(edge: .top, spacing: 0) {
                            VStack(spacing: 0) {
                                LadeBanner()
                                filterLeiste
                            }
                        }
                }
            }
            .navigationSplitViewColumnWidth(min: 460, ideal: 640)
        } detail: {
            detail
                .navigationSplitViewColumnWidth(min: 320, ideal: 380)
        }
        .searchable(text: $suchtext, placement: .toolbar, prompt: "Titel oder Thema")
        .toolbar { werkzeuge }
        .sheet(item: $blatt) { b in
            switch b {
            case .filter:
                FilterEditorView(
                    filter: $filter,
                    gespeicherterFilter: gespeicherterFilter,
                    onSpeichern: { name in filterSpeichern(name) },
                    onAktualisieren: {
                        if let g = gespeicherterFilter { filterStore.aktualisieren(g.id, filter: filter) }
                    }
                )
            case .willkommen:
                WillkommenView()
            }
        }
        .alert(downloads.hinweis?.titel ?? "",
               isPresented: Binding(get: { downloads.hinweis != nil },
                                    set: { if !$0 { downloads.hinweis = nil } }),
               presenting: downloads.hinweis) { h in
            if h.erneut.isEmpty {
                Button("OK") { downloads.hinweis = nil }
            } else {
                Button("Erneut laden") { downloads.erneutHinzufuegen(h.erneut); downloads.hinweis = nil }
                Button("Abbrechen", role: .cancel) { downloads.hinweis = nil }
            }
        } message: { h in
            Text(h.text)
        }
        .onAppear {
            if !einrichtungFertig { blatt = .willkommen }
        }
        .onChange(of: bereich) { _, neu in
            if case .gespeichert(let id) = neu, let g = filterStore.eintrag(id) {
                filter = g.filter
            }
            // Tabellenauswahl erst nach dem Ereignis leeren (vermeidet die NSTableView-Warnung)
            DispatchQueue.main.async { auswahl = [] }
        }
        .task(id: Neuberechnung(bereich: bereich, suchtext: suchtext, filter: filter,
                                filme: filmliste.filme.count, imdb: imdb.treffer.count,
                                sortierung: sortierung, ausgeblendet: senderStore.ausgeblendet)) {
            await neuBerechnen()
        }
        .task(id: Zuordnung(filme: filmliste.filme.count, index: imdb.stand)) {
            await imdb.zuordnen(filme: filmliste.filme)
        }
    }

    // MARK: Teile

    @ToolbarContentBuilder
    private var werkzeuge: some ToolbarContent {
        ToolbarItem {
            Button {
                blatt = .filter
            } label: {
                Label("Filter", systemImage: filter.istAktiv
                      ? "line.3.horizontal.decrease.circle.fill"
                      : "line.3.horizontal.decrease.circle")
            }
            .help(filter.istAktiv ? "\(filter.zusammenfassung.count) Filter aktiv" : "Filter einstellen")
            .disabled(bereich == .downloads)
        }
        ToolbarItem {
            if let p = downloads.gesamtFortschritt {
                Button { bereich = .downloads } label: {
                    ProgressView(value: p)
                        .progressViewStyle(.circular)
                        .controlSize(.small)
                }
                .help("Download läuft – \(Int(p * 100)) %")
            }
        }
        ToolbarItem {
            Button {
                Task { await filmliste.laden(erzwingen: true) }
            } label: {
                Label("Aktualisieren", systemImage: "arrow.clockwise")
            }
            .help("Filmliste neu laden (⌘R)")
            .disabled(laedt)
        }
    }

    /// Zeigt die aktiven Filter als Kästchen; ✕ entfernt einen Filter.
    @ViewBuilder
    private var filterLeiste: some View {
        let teile = filter.zusammenfassung
        if !teile.isEmpty || rechnet {
            HStack(spacing: 6) {
                Image(systemName: "line.3.horizontal.decrease.circle.fill")
                    .foregroundStyle(.tint)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(teile) { teil in
                            HStack(spacing: 4) {
                                Text(teil.text)
                                Button {
                                    filter.zuruecksetzen(teil.id)
                                } label: {
                                    Image(systemName: "xmark")
                                        .font(.system(size: 8, weight: .bold))
                                }
                                .buttonStyle(.plain)
                                .help("Diesen Filter entfernen")
                            }
                            .font(.caption)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(.tint.opacity(0.15), in: Capsule())
                        }
                    }
                }
                if rechnet { ProgressView().controlSize(.small) }
                Button("Bearbeiten …") { blatt = .filter }
                    .buttonStyle(.link)
                    .font(.caption)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(.bar)
            .overlay(alignment: .bottom) { Divider() }
        }
    }

    @ViewBuilder
    private var detail: some View {
        if bereich == .downloads {
            ContentUnavailableView("Downloads", systemImage: "arrow.down.circle",
                                   description: Text("Fertige Filme liegen im Zielordner aus den Einstellungen."))
        } else if auswahl.count == 1, let z = zeilen.first(where: { auswahl.contains($0.id) }) {
            FilmDetailView(zeile: z)
                .id(z.id)
        } else if auswahl.count > 1 {
            ContentUnavailableView {
                Label("\(auswahl.count) Sendungen ausgewählt", systemImage: "film.stack")
            } actions: {
                Button("Alle laden") {
                    downloads.hinzufuegen(zeilen.filter { auswahl.contains($0.id) })
                }
                .buttonStyle(.borderedProminent)
            }
        } else {
            ContentUnavailableView("Keine Sendung ausgewählt",
                                   systemImage: "film",
                                   description: Text("Wähle links eine Sendung aus."))
        }
    }

    private var gespeicherterFilter: GespeicherterFilter? {
        if case .gespeichert(let id) = bereich { return filterStore.eintrag(id) }
        return nil
    }

    private var titel: String {
        gespeicherterFilter?.name ?? bereich.titel
    }

    private var laedt: Bool {
        if case .laedt = filmliste.zustand { return true }
        return false
    }

    private var untertitel: String {
        let zahl = trefferGesamt.formatted()
        return trefferGesamt > maxZeilen
            ? "\(zahl) Treffer, die ersten \(maxZeilen.formatted()) werden gezeigt"
            : "\(zahl) Treffer"
    }

    @ViewBuilder
    private var statusOverlay: some View {
        switch filmliste.zustand {
        case .laedt(let text):
            ProgressView(text)
                .padding()
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
        case .fehler(let text):
            ContentUnavailableView {
                Label("Filmliste nicht verfügbar", systemImage: "exclamationmark.triangle")
            } description: {
                Text(text)
            } actions: {
                Button("Erneut versuchen") { Task { await filmliste.laden(erzwingen: true) } }
            }
        case .bereit where zeilen.isEmpty && !rechnet:
            if !suchtext.isEmpty {
                ContentUnavailableView.search(text: suchtext)
            } else if (bereich == .serien || filter.art == .serien) && imdb.treffer.isEmpty {
                ContentUnavailableView("Serien brauchen Bewertungsdaten",
                                       systemImage: "rectangle.stack",
                                       description: Text("Sobald die IMDb-Daten bereit sind, erscheinen hier die Serien."))
            } else {
                ContentUnavailableView {
                    Label("Nichts gefunden", systemImage: "line.3.horizontal.decrease.circle")
                } description: {
                    Text(imdb.laedt && filter.imdbMindestWertung > 0
                         ? "Die IMDb-Filter greifen, sobald die Bewertungen geladen sind."
                         : "Kein Eintrag passt zu den Filtern.")
                } actions: {
                    Button("Filter anpassen …") { blatt = .filter }
                }
            }
        default:
            EmptyView()
        }
    }

    /// Neuer Filter merkt sich auch den gerade gewählten Bereich.
    private func filterSpeichern(_ name: String) {
        var neu = filter
        if neu.art == .alles {
            if bereich == .spielfilme { neu.art = .spielfilme }
            if bereich == .serien { neu.art = .serien }
        }
        if case .sender(let s) = bereich, neu.sender.isEmpty { neu.sender = [s] }
        let eintrag = filterStore.speichern(name: name, filter: neu)
        bereich = .gespeichert(eintrag.id)
    }

    private func neuBerechnen() async {
        // Kurz warten, damit schnelles Tippen oder Schieben nicht jedes Mal rechnet.
        try? await Task.sleep(for: .milliseconds(120))
        guard !Task.isCancelled else { return }
        rechnet = true
        let regel = FilmAuswahl(bereich: bereich, suchtext: suchtext, filter: filter,
                                ausgeblendet: senderStore.ausgeblendet)
        let ergebnis = await FilmAuswahl.berechnen(regel, filme: filmliste.filme, imdb: imdb.treffer,
                                                   sortierung: sortierung, grenze: maxZeilen)
        guard !Task.isCancelled, let ergebnis else { return }
        zeilen = ergebnis.zeilen
        trefferGesamt = ergebnis.gesamt
        rechnet = false
    }
}

/// Auslöser für eine Neuberechnung der angezeigten Liste.
private struct Neuberechnung: Equatable {
    let bereich: Bereich
    let suchtext: String
    let filter: FilmFilter
    let filme: Int
    let imdb: Int
    let sortierung: [KeyPathComparator<FilmZeile>]
    let ausgeblendet: Set<String>
}

/// Auslöser für die IMDb-Zuordnung.
private struct Zuordnung: Equatable {
    let filme: Int
    let index: Date?
}
