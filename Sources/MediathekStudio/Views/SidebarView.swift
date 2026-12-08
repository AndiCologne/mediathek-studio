import SwiftUI

struct SidebarView: View {
    @Environment(FilmlistService.self) private var filmliste
    @Environment(ImdbService.self) private var imdb
    @Environment(FilterStore.self) private var filterStore
    @Environment(DownloadManager.self) private var downloads
    @Environment(SenderStore.self) private var senderStore
    @Binding var bereich: Bereich

    @State private var umbenennen: GespeicherterFilter?
    @State private var neuerName = ""
    @State private var ausgeblendetOffen = false

    var body: some View {
        List(selection: auswahl) {
            Section("Bibliothek") {
                Label("Spielfilme", systemImage: "film").tag(Bereich.spielfilme)
                Label("Serien", systemImage: "rectangle.stack").tag(Bereich.serien)
                Label("Alle Sendungen", systemImage: "tv").tag(Bereich.alle)
            }

            Section {
                Label("Downloads", systemImage: "arrow.down.circle")
                    .badge(downloads.anzahlOffen)
                    .tag(Bereich.downloads)
            }

            if !filterStore.filter.isEmpty {
                Section("Meine Filter") {
                    ForEach(filterStore.filter) { f in
                        Label(f.name, systemImage: "line.3.horizontal.decrease.circle")
                            .tag(Bereich.gespeichert(f.id))
                            .contextMenu {
                                Button("Umbenennen …") { neuerName = f.name; umbenennen = f }
                                Button("Löschen", role: .destructive) {
                                    if bereich == .gespeichert(f.id) { bereich = .spielfilme }
                                    filterStore.loeschen(f.id)
                                }
                            }
                    }
                }
            }

            ForEach(SenderGruppe.allCases) { gruppe in
                let sender = filmliste.senderListe.filter {
                    SenderGruppe.gruppe(fuer: $0) == gruppe && !senderStore.istAusgeblendet($0)
                }
                if !sender.isEmpty {
                    Section(gruppe.rawValue) {
                        ForEach(sender, id: \.self) { name in
                            Label(name, systemImage: "antenna.radiowaves.left.and.right")
                                .tag(Bereich.sender(name))
                                .contextMenu {
                                    Button("Ausblenden") { DispatchQueue.main.async { senderStore.setzen(name, sichtbar: false) } }
                                }
                        }
                    }
                }
            }

            let versteckt = filmliste.senderListe.filter { senderStore.istAusgeblendet($0) }
            if !versteckt.isEmpty {
                Section("Ausgeblendet (\(versteckt.count))", isExpanded: $ausgeblendetOffen) {
                    ForEach(versteckt, id: \.self) { name in
                        Label(name, systemImage: "eye.slash")
                            .foregroundStyle(.secondary)
                            .tag(Bereich.sender(name))
                            .contextMenu {
                                Button("Einblenden") { DispatchQueue.main.async { senderStore.setzen(name, sichtbar: true) } }
                            }
                    }
                }
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .bottom) { statuszeile }
        .alert("Filter umbenennen", isPresented: Binding(get: { umbenennen != nil }, set: { if !$0 { umbenennen = nil } })) {
            TextField("Name", text: $neuerName)
            Button("Umbenennen") {
                if let f = umbenennen, !neuerName.trimmingCharacters(in: .whitespaces).isEmpty {
                    filterStore.umbenennen(f.id, in: neuerName)
                }
                umbenennen = nil
            }
            Button("Abbrechen", role: .cancel) { umbenennen = nil }
        }
    }

    private var statuszeile: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let stand = filmliste.stand {
                Text("Filmliste vom \(stand.formatted(date: .abbreviated, time: .shortened))")
            }
            switch imdb.zustand {
            case .laedt(let text):
                HStack(spacing: 6) {
                    ProgressView().controlSize(.mini)
                    Text(text).lineLimit(2)
                }
            case .fehler(let text):
                Text("IMDb: \(text)").foregroundStyle(.orange).lineLimit(2)
            case .bereit:
                if let stand = imdb.stand {
                    Text("IMDb-Daten vom \(stand.formatted(date: .abbreviated, time: .omitted))")
                }
            default:
                EmptyView()
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }

    /// List braucht eine optionale Auswahl.
    /// List braucht eine optionale Auswahl. Die Änderung wird erst nach dem
    /// Auswahl-Ereignis der Liste weitergegeben – sonst baut SwiftUI die Liste
    /// mitten im Ereignis um (Warnung „reentrant operation in its NSTableView delegate“).
    private var auswahl: Binding<Bereich?> {
        Binding(get: { bereich }, set: { neu in
            guard let neu, neu != bereich else { return }
            DispatchQueue.main.async { bereich = neu }
        })
    }
}
