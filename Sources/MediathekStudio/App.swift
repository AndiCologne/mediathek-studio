import SwiftUI
import AppKit

@main
struct MediathekStudioApp: App {
    @State private var filmliste = FilmlistService()
    @State private var imdb = ImdbService()
    @State private var filterStore = FilterStore()
    @State private var downloads = DownloadManager()
    @State private var senderStore = SenderStore()

    init() {
        // Wird von app_bauen.sh genutzt: Symbol als .iconset ausgeben und beenden.
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--icon-export"), i + 1 < args.count {
            try? AppIconView.iconsetSchreiben(nach: URL(fileURLWithPath: args[i + 1]))
            exit(0)
        }
        // Standard-Speicherort: der Downloads-Ordner des Benutzers
        if (UserDefaults.standard.string(forKey: "zielordner") ?? "").isEmpty,
           let downloads = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first {
            UserDefaults.standard.set(downloads.path, forKey: "zielordner")
        }
        // Beim Start aus dem Terminal als normale App im Dock erscheinen.
        NSApplication.shared.setActivationPolicy(.regular)
        Task { @MainActor in
            if Bundle.main.bundleIdentifier == nil, let symbol = AppIconView.bild(pixel: 512) {
                NSApplication.shared.applicationIconImage = symbol
            }
            NSApplication.shared.activate(ignoringOtherApps: true)
        }
    }

    var body: some Scene {
        WindowGroup("Mediathek Studio") {
            ContentView()
                .environment(filmliste)
                .environment(imdb)
                .environment(filterStore)
                .environment(downloads)
                .environment(senderStore)
                .frame(minWidth: 1000, minHeight: 600)
                .task {
                    async let liste: Void = filmliste.laden()
                    async let bewertungen: Void = imdb.vorbereiten()
                    _ = await (liste, bewertungen)
                }
        }
        .commands {
            CommandGroup(after: .newItem) {
                Button("Filmliste aktualisieren") {
                    Task { await filmliste.laden(erzwingen: true) }
                }
                .keyboardShortcut("r", modifiers: [.command])
            }
        }

        Settings {
            SettingsView()
                .environment(filmliste)
                .environment(imdb)
                .environment(senderStore)
        }
    }
}
