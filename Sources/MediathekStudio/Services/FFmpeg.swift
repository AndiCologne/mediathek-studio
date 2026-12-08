import Foundation

/// Export-Vorgaben wie bei HandBrake.
enum ExportPreset: String, CaseIterable, Identifiable, Sendable {
    case hevc1080 = "HEVC 1080p (empfohlen)"
    case hevc720 = "HEVC 720p (platzsparend)"
    case h2641080 = "H.264 1080p (kompatibel)"
    case original = "Original behalten"

    var id: String { rawValue }

    var beschreibung: String {
        switch self {
        case .hevc1080: return "Volle HD-Qualität, etwa halb so groß wie das Original."
        case .hevc720: return "Gut für Tablets und kleinere Fernseher, sehr platzsparend."
        case .h2641080: return "Läuft auf jedem Gerät, Dateien sind größer."
        case .original: return "Keine Umwandlung, nur in MP4 verpacken. Am schnellsten."
        }
    }

    /// ffmpeg-Argumente für Video und Ton.
    var argumente: [String] {
        switch self {
        case .hevc1080:
            return ["-vf", "scale=w='min(1920,iw)':h=-2",
                    "-c:v", "hevc_videotoolbox", "-q:v", "60", "-tag:v", "hvc1",
                    "-c:a", "aac", "-b:a", "192k"]
        case .hevc720:
            return ["-vf", "scale=w='min(1280,iw)':h=-2",
                    "-c:v", "hevc_videotoolbox", "-q:v", "55", "-tag:v", "hvc1",
                    "-c:a", "aac", "-b:a", "160k"]
        case .h2641080:
            return ["-vf", "scale=w='min(1920,iw)':h=-2",
                    "-c:v", "h264_videotoolbox", "-q:v", "65",
                    "-c:a", "aac", "-b:a", "192k"]
        case .original:
            return ["-c", "copy"]
        }
    }
}

enum FFmpegFehler: LocalizedError {
    case nichtGefunden
    case keinVideo
    case abbruch(String)

    var errorDescription: String? {
        switch self {
        case .nichtGefunden: return "ffmpeg wurde nicht gefunden. Installiere es mit „brew install ffmpeg“."
        case .keinVideo: return "In der Quelle wurde keine Videospur gefunden."
        case .abbruch(let text): return text
        }
    }
}

enum FFmpeg {
    /// Zuerst die mitgelieferte Version, sonst Homebrew.
    static func pfad(_ name: String) -> URL? {
        if let eigen = Bundle.main.url(forAuxiliaryExecutable: name) { return eigen }
        for ordner in ["/opt/homebrew/bin", "/usr/local/bin"] {
            let p = "\(ordner)/\(name)"
            if FileManager.default.isExecutableFile(atPath: p) { return URL(fileURLWithPath: p) }
        }
        return nil
    }

    // MARK: Spurwahl

    private struct Probe: Decodable {
        struct Spur: Decodable {
            let index: Int
            let codec_type: String?
            let height: Int?
            let bit_rate: String?
            let tags: [String: String]?
        }
        let streams: [Spur]
    }

    struct Spuren: Sendable {
        let video: Int
        let audio: Int?
    }

    /// Beste Videospur, deutsche Tonspur ohne Hörfassung.
    static func spurenWaehlen(url: String) async throws -> Spuren {
        guard let probe = pfad("ffprobe") else { throw FFmpegFehler.nichtGefunden }
        let daten = try await ausfuehrenMitAusgabe(probe, [
            "-v", "error", "-print_format", "json", "-show_streams", url
        ])
        let ergebnis = try JSONDecoder().decode(Probe.self, from: daten)

        let videos = ergebnis.streams.filter { $0.codec_type == "video" }
        func videoPunkte(_ s: Probe.Spur) -> Int {
            let rate = Int(s.bit_rate ?? "") ?? Int(s.tags?["variant_bitrate"] ?? "") ?? 0
            return (s.height ?? 0) * 1_000_000 + min(rate / 1000, 999_999)
        }
        guard let video = videos.max(by: { videoPunkte($0) < videoPunkte($1) }) else {
            throw FFmpegFehler.keinVideo
        }

        func punkte(_ s: Probe.Spur) -> Int {
            let tags = (s.tags ?? [:]).mapValues { $0.lowercased() }
            let sprache = tags["language"] ?? ""
            let text = tags.values.joined(separator: " ")
            var p = 0
            if ["deu", "ger", "de"].contains(sprache) { p += 10 }
            if text.contains("audiodeskription") || text.contains("hörfassung")
                || text.contains("audio description") || tags["comment"] == "visual impaired" { p -= 20 }
            if text.contains("original") || text.contains("klare sprache") { p -= 5 }
            return p
        }
        let audio = ergebnis.streams
            .filter { $0.codec_type == "audio" }
            .max { punkte($0) == punkte($1) ? $0.index > $1.index : punkte($0) < punkte($1) }

        return Spuren(video: video.index, audio: audio?.index)
    }

    // MARK: Prozesse

    static func ausfuehrenMitAusgabe(_ programm: URL, _ argumente: [String]) async throws -> Data {
        try await withCheckedThrowingContinuation { fortsetzung in
            let p = Process()
            p.executableURL = programm
            p.arguments = argumente
            let aus = Pipe()
            p.standardOutput = aus
            p.standardError = FileHandle.nullDevice
            do { try p.run() } catch { fortsetzung.resume(throwing: error); return }
            DispatchQueue.global().async {
                let daten = aus.fileHandleForReading.readDataToEndOfFile()
                p.waitUntilExit()
                if p.terminationStatus == 0 {
                    fortsetzung.resume(returning: daten)
                } else {
                    fortsetzung.resume(throwing: FFmpegFehler.abbruch("Quelle nicht erreichbar (ffprobe \(p.terminationStatus))."))
                }
            }
        }
    }

    /// Startet ffmpeg und meldet den Fortschritt (0…1).
    static func umwandeln(
        quelle: String,
        ziel: URL,
        spuren: Spuren,
        preset: ExportPreset,
        dauer: Int,
        prozessGestartet: @escaping @Sendable (Process) -> Void,
        fortschritt: @escaping @Sendable (Double) -> Void
    ) async throws {
        guard let ffmpeg = pfad("ffmpeg") else { throw FFmpegFehler.nichtGefunden }
        var args = ["-hide_banner", "-nostdin", "-y", "-loglevel", "error",
                    "-reconnect", "1", "-reconnect_streamed", "1", "-reconnect_delay_max", "10",
                    "-i", quelle,
                    "-map", "0:\(spuren.video)"]
        if let a = spuren.audio { args += ["-map", "0:\(a)"] }
        args += preset.argumente
        args += ["-movflags", "+faststart", "-progress", "pipe:1", ziel.path]

        let protokoll = Protokoll()
        try await withCheckedThrowingContinuation { (fortsetzung: CheckedContinuation<Void, Error>) in
            let p = Process()
            p.executableURL = ffmpeg
            p.arguments = args
            let aus = Pipe(), fehler = Pipe()
            p.standardOutput = aus
            p.standardError = fehler

            aus.fileHandleForReading.readabilityHandler = { h in
                guard let text = String(data: h.availableData, encoding: .utf8) else { return }
                for zeile in text.split(separator: "\n") where zeile.hasPrefix("out_time_us=") || zeile.hasPrefix("out_time_ms=") {
                    if let us = Double(zeile.split(separator: "=").last ?? ""), dauer > 0 {
                        fortschritt(min(1, us / 1_000_000 / Double(dauer)))
                    }
                }
            }
            fehler.fileHandleForReading.readabilityHandler = { h in
                protokoll.anhaengen(h.availableData)
            }
            p.terminationHandler = { prozess in
                aus.fileHandleForReading.readabilityHandler = nil
                fehler.fileHandleForReading.readabilityHandler = nil
                if prozess.terminationStatus == 0 {
                    fortsetzung.resume()
                } else if prozess.terminationReason == .uncaughtSignal {
                    fortsetzung.resume(throwing: CancellationError())
                } else {
                    let meldung = protokoll.text.isEmpty ? "ffmpeg ist mit Fehler \(prozess.terminationStatus) beendet." : protokoll.text
                    fortsetzung.resume(throwing: FFmpegFehler.abbruch(meldung))
                }
            }
            do {
                try p.run()
                prozessGestartet(p)
            } catch {
                fortsetzung.resume(throwing: error)
            }
        }
    }

    /// Sammelt die letzten Fehlermeldungen von ffmpeg.
    private final class Protokoll: @unchecked Sendable {
        private var daten = Data()
        private let sperre = NSLock()
        func anhaengen(_ d: Data) {
            sperre.lock(); defer { sperre.unlock() }
            daten.append(d)
            if daten.count > 4000 { daten = daten.suffix(2000) }
        }
        var text: String {
            sperre.lock(); defer { sperre.unlock() }
            let zeilen = String(decoding: daten, as: UTF8.self).split(separator: "\n").suffix(3)
            return zeilen.joined(separator: "\n")
        }
    }
}
