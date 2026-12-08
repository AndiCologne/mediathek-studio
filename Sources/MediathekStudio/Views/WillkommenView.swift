import SwiftUI
import AppKit

/// Erscheint beim ersten Start: Zielordner wählen, Ladefortschritt sehen.
struct WillkommenView: View {
    @Environment(FilmlistService.self) private var filmliste
    @Environment(ImdbService.self) private var imdb
    @Environment(\.dismiss) private var dismiss
    @AppStorage("zielordner") private var zielordner = ""
    @AppStorage("einrichtungFertig") private var einrichtungFertig = false

    var body: some View {
        VStack(spacing: 22) {
            AppIconView(groesse: 96)

            VStack(spacing: 6) {
                Text("Willkommen bei Mediathek Studio")
                    .font(.title.weight(.semibold))
                Text("Filme und Serien aus ARD, ZDF, arte und 3sat finden, laden und platzsparend ablegen.")
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }

            VStack(spacing: 0) {
                schritt(nummer: 1, titel: "Filmliste", text: filmlisteText, fertig: filmliste.zustand == .bereit) {
                    if case .laedt = filmliste.zustand { ProgressView().controlSize(.small) }
                }
                Divider().padding(.leading, 44)
                schritt(nummer: 2, titel: "Bewertungen und Genres (IMDb)", text: imdbText, fertig: imdb.zustand == .bereit) {
                    if let p = imdb.fortschritt {
                        ProgressView(value: p).frame(width: 90)
                    } else if imdb.laedt {
                        ProgressView().controlSize(.small)
                    }
                }
                Divider().padding(.leading, 44)
                schritt(nummer: 3, titel: "Speicherort für Filme", text: zielordner, fertig: !zielordner.isEmpty) {
                    Button("Ändern …", action: ordnerWaehlen)
                }
            }
            .padding(.vertical, 4)
            .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 12))

            Text("Du kannst sofort loslegen. Bewertungen erscheinen automatisch, sobald sie fertig geladen sind.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            Button {
                einrichtungFertig = true
                dismiss()
            } label: {
                Text("Los geht’s").frame(minWidth: 140)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .keyboardShortcut(.defaultAction)
        }
        .padding(32)
        .frame(width: 540)
        .interactiveDismissDisabled()
    }

    private var filmlisteText: String {
        switch filmliste.zustand {
        case .bereit: return "\(filmliste.filme.count.formatted()) Sendungen geladen"
        case .laedt(let t): return t
        case .fehler(let t): return "Fehler: \(t)"
        case .leer: return "Wartet …"
        }
    }

    private var imdbText: String {
        switch imdb.zustand {
        case .bereit: return "Bereit"
        case .laedt(let t):
            if let p = imdb.fortschritt { return "\(t) \(Int(p * 100)) %" }
            return t
        case .fehler(let t): return "Fehler: \(t)"
        case .aus: return "Ausgeschaltet"
        case .leer: return "Wartet … (einmalig etwa 700 MB)"
        }
    }

    private func schritt<Zusatz: View>(nummer: Int, titel: String, text: String, fertig: Bool,
                                       @ViewBuilder zusatz: () -> Zusatz) -> some View {
        HStack(spacing: 12) {
            ZStack {
                Circle().fill(fertig ? Color.green : Color.secondary.opacity(0.25))
                if fertig {
                    Image(systemName: "checkmark").font(.system(size: 12, weight: .bold)).foregroundStyle(.white)
                } else {
                    Text("\(nummer)").font(.system(size: 12, weight: .bold))
                }
            }
            .frame(width: 22, height: 22)
            VStack(alignment: .leading, spacing: 2) {
                Text(titel).font(.headline)
                Text(text).font(.caption).foregroundStyle(.secondary).lineLimit(2).truncationMode(.middle)
            }
            Spacer()
            zusatz()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }

    private func ordnerWaehlen() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Auswählen"
        if !zielordner.isEmpty { panel.directoryURL = URL(fileURLWithPath: zielordner) }
        if panel.runModal() == .OK, let url = panel.url {
            zielordner = url.path
        }
    }
}

/// Leiste über der Liste, solange die Bewertungen geladen werden.
struct LadeBanner: View {
    @Environment(ImdbService.self) private var imdb

    var body: some View {
        if case .laedt(let text) = imdb.zustand {
            HStack(spacing: 12) {
                Image(systemName: "star.circle.fill")
                    .font(.title2)
                    .foregroundStyle(.yellow)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Bewertungen und Genres werden vorbereitet")
                        .font(.callout.weight(.semibold))
                    Text("\(text) Du kannst die Liste schon benutzen.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if let p = imdb.fortschritt {
                    ProgressView(value: p).frame(width: 140)
                    Text("\(Int(p * 100)) %").font(.caption).monospacedDigit().foregroundStyle(.secondary)
                } else {
                    ProgressView().controlSize(.small)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(.yellow.opacity(0.12))
            .overlay(alignment: .bottom) { Divider() }
        }
    }
}
