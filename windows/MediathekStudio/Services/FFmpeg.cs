using System.Diagnostics;
using System.Globalization;
using System.Text;
using System.Text.Json;

namespace MediathekStudio.Services;

public sealed class FFmpegFehler(string meldung) : Exception(meldung);

/// <summary>Spurwahl und Umwandlung mit ffmpeg. ffmpeg liegt im Programmordner (vom Installer mitgeliefert).</summary>
public static class FFmpeg
{
    public static string? Pfad(string name)
    {
        var mitgeliefert = Path.Combine(AppContext.BaseDirectory, "ffmpeg", name + ".exe");
        if (File.Exists(mitgeliefert)) return mitgeliefert;
        // Sonst im PATH suchen (z. B. per winget installiert)
        foreach (var ordner in (Environment.GetEnvironmentVariable("PATH") ?? "").Split(Path.PathSeparator))
        {
            try
            {
                var p = Path.Combine(ordner.Trim(), name + ".exe");
                if (File.Exists(p)) return p;
            }
            catch { /* ungültiger Eintrag */ }
        }
        return null;
    }

    // MARK: Encoder-Erkennung

    /// <summary>Grafikkarten-Encoder in der Reihenfolge, in der sie probiert werden.</summary>
    private static readonly string[] Hardware = ["nvenc", "qsv", "amf"];

    private static readonly Dictionary<string, bool> Funktioniert = new();
    private static readonly SemaphoreSlim Sperre = new(1, 1);

    /// <summary>Probiert einen Encoder mit einem winzigen Testbild aus.</summary>
    private static async Task<bool> TesteAsync(string encoder)
    {
        if (Funktioniert.TryGetValue(encoder, out var ok)) return ok;
        var ffmpeg = Pfad("ffmpeg");
        if (ffmpeg is null) return false;
        try
        {
            var psi = new ProcessStartInfo(ffmpeg)
            {
                CreateNoWindow = true,
                UseShellExecute = false,
                RedirectStandardError = true,
                RedirectStandardOutput = true
            };
            foreach (var a in new[] { "-hide_banner", "-nostdin", "-f", "lavfi", "-i", "color=c=black:s=320x240:d=0.2",
                                      "-frames:v", "2", "-c:v", encoder, "-f", "null", "-" })
                psi.ArgumentList.Add(a);
            using var p = Process.Start(psi)!;
            _ = p.StandardError.ReadToEndAsync();
            _ = p.StandardOutput.ReadToEndAsync();
            using var cts = new CancellationTokenSource(TimeSpan.FromSeconds(20));
            await p.WaitForExitAsync(cts.Token);
            ok = p.ExitCode == 0;
        }
        catch
        {
            ok = false;
        }
        Funktioniert[encoder] = ok;
        return ok;
    }

    /// <summary>Bester verfügbarer Encoder für hevc oder h264.</summary>
    public static async Task<string> EncoderAsync(string codec)
    {
        await Sperre.WaitAsync();
        try
        {
            foreach (var hw in Hardware)
            {
                var name = $"{codec}_{hw}";
                if (await TesteAsync(name)) return name;
            }
            return codec == "hevc" ? "libx265" : "libx264";
        }
        finally
        {
            Sperre.Release();
        }
    }

    public static string EncoderName(string encoder) => encoder switch
    {
        _ when encoder.EndsWith("_nvenc") => "NVIDIA-Grafikkarte",
        _ when encoder.EndsWith("_qsv") => "Intel-Grafik (Quick Sync)",
        _ when encoder.EndsWith("_amf") => "AMD-Grafikkarte",
        _ => "Prozessor (langsamer)"
    };

    /// <summary>ffmpeg-Argumente für Video und Ton.</summary>
    public static async Task<List<string>> ArgumenteAsync(ExportPreset preset)
    {
        if (preset == ExportPreset.Original) return ["-c", "copy"];

        var hevc = preset != ExportPreset.H264_1080;
        var breite = preset == ExportPreset.Hevc720 ? 1280 : 1920;
        var encoder = await EncoderAsync(hevc ? "hevc" : "h264");
        // Qualität: kleiner = besser. 720p darf etwas stärker komprimieren.
        var q = hevc ? (preset == ExportPreset.Hevc720 ? 28 : 26) : 23;

        var args = new List<string> { "-vf", $"scale=w='min({breite},iw)':h=-2", "-c:v", encoder };
        if (encoder.EndsWith("_nvenc"))
            args.AddRange(["-preset", "p5", "-rc", "vbr", "-cq", q.ToString(), "-b:v", "0"]);
        else if (encoder.EndsWith("_qsv"))
            args.AddRange(["-global_quality", q.ToString(), "-look_ahead", "0"]);
        else if (encoder.EndsWith("_amf"))
            args.AddRange(["-quality", "quality", "-rc", "cqp", "-qp_i", (q - 2).ToString(), "-qp_p", q.ToString()]);
        else
            args.AddRange(["-preset", "medium", "-crf", (hevc ? q - 2 : q - 2).ToString()]);
        if (hevc) args.AddRange(["-tag:v", "hvc1"]);
        // Intel Quick Sync braucht nv12, alle anderen nehmen yuv420p
        args.AddRange(["-pix_fmt", encoder.EndsWith("_qsv") ? "nv12" : "yuv420p", "-c:a", "aac", "-b:a", preset == ExportPreset.Hevc720 ? "160k" : "192k"]);
        return args;
    }

    // MARK: Spurwahl

    public sealed record Spuren(int Video, int? Audio);

    /// <summary>Beste Videospur, deutsche Tonspur ohne Hörfassung.</summary>
    public static async Task<Spuren> SpurenWaehlenAsync(string url, CancellationToken abbruch)
    {
        var probe = Pfad("ffprobe") ?? throw new FFmpegFehler("ffprobe wurde nicht gefunden. Bitte Mediathek Studio neu installieren.");
        var psi = new ProcessStartInfo(probe)
        {
            CreateNoWindow = true,
            UseShellExecute = false,
            RedirectStandardOutput = true,
            RedirectStandardError = true,
            StandardOutputEncoding = Encoding.UTF8
        };
        foreach (var a in new[] { "-v", "error", "-print_format", "json", "-show_streams", url }) psi.ArgumentList.Add(a);
        using var p = Process.Start(psi)!;
        var ausgabe = p.StandardOutput.ReadToEndAsync(abbruch);
        _ = p.StandardError.ReadToEndAsync(abbruch);
        await p.WaitForExitAsync(abbruch);
        if (p.ExitCode != 0) throw new FFmpegFehler($"Quelle nicht erreichbar (ffprobe {p.ExitCode}).");

        using var doc = JsonDocument.Parse(await ausgabe);
        var streams = doc.RootElement.GetProperty("streams").EnumerateArray().ToList();

        static string Tag(JsonElement s, string name) =>
            s.TryGetProperty("tags", out var t) && t.TryGetProperty(name, out var v) ? (v.GetString() ?? "").ToLowerInvariant() : "";
        static int Zahl(JsonElement s, string name)
        {
            if (!s.TryGetProperty(name, out var v)) return 0;
            if (v.ValueKind == JsonValueKind.Number) return v.GetInt32();
            return int.TryParse(v.GetString(), NumberStyles.Integer, CultureInfo.InvariantCulture, out var i) ? i : 0;
        }
        static string Typ(JsonElement s) => s.TryGetProperty("codec_type", out var t) ? t.GetString() ?? "" : "";

        var videos = streams.Where(s => Typ(s) == "video").ToList();
        if (videos.Count == 0) throw new FFmpegFehler("In der Quelle wurde keine Videospur gefunden.");
        var video = videos.MaxBy(s =>
        {
            var rate = Zahl(s, "bit_rate");
            if (rate == 0 && int.TryParse(Tag(s, "variant_bitrate"), out var vr)) rate = vr;
            return (long)Zahl(s, "height") * 1_000_000 + Math.Min(rate / 1000, 999_999);
        });

        int Punkte(JsonElement s)
        {
            var sprache = Tag(s, "language");
            var text = string.Join(" ", new[] { "title", "comment", "name", "language" }.Select(n => Tag(s, n)));
            var punkte = 0;
            if (sprache is "deu" or "ger" or "de") punkte += 10;
            if (text.Contains("audiodeskription") || text.Contains("hörfassung") || text.Contains("audio description")
                || text.Contains("visual impaired")) punkte -= 20;
            if (text.Contains("original") || text.Contains("klare sprache")) punkte -= 5;
            return punkte;
        }
        var audios = streams.Where(s => Typ(s) == "audio").ToList();
        int? audio = audios.Count == 0 ? null
            : audios.OrderByDescending(Punkte).ThenBy(s => Zahl(s, "index")).Select(s => Zahl(s, "index")).First();

        return new Spuren(Zahl(video, "index"), audio);
    }

    // MARK: Umwandeln

    public static async Task UmwandelnAsync(string quelle, string ziel, Spuren spuren, ExportPreset preset,
        int dauer, Action<double> fortschritt, CancellationToken abbruch, int maxSekunden = 0)
    {
        var nochmal = false;
        try
        {
            await EinmalUmwandelnAsync(quelle, ziel, spuren, preset, dauer, fortschritt, abbruch, maxSekunden);
        }
        catch (FFmpegFehler) when (!abbruch.IsCancellationRequested && preset != ExportPreset.Original)
        {
            if (!await HardwareAbschaltenAsync(preset)) throw;
            nochmal = true;
        }
        if (nochmal)
        {
            // Der Grafikkarten-Encoder hat versagt: noch einmal mit dem Prozessor
            fortschritt(0);
            await EinmalUmwandelnAsync(quelle, ziel, spuren, preset, dauer, fortschritt, abbruch, maxSekunden);
        }
    }

    /// <summary>Markiert den benutzten Hardware-Encoder als defekt. true, wenn es einer war.</summary>
    private static async Task<bool> HardwareAbschaltenAsync(ExportPreset preset)
    {
        var encoder = await EncoderAsync(preset == ExportPreset.H264_1080 ? "h264" : "hevc");
        if (encoder.StartsWith("lib")) return false;
        Funktioniert[encoder] = false;
        return true;
    }

    private static async Task EinmalUmwandelnAsync(string quelle, string ziel, Spuren spuren, ExportPreset preset,
        int dauer, Action<double> fortschritt, CancellationToken abbruch, int maxSekunden)
    {
        var ffmpeg = Pfad("ffmpeg") ?? throw new FFmpegFehler("ffmpeg wurde nicht gefunden. Bitte Mediathek Studio neu installieren.");
        var args = new List<string>
        {
            "-hide_banner", "-nostdin", "-y", "-loglevel", "error",
            "-reconnect", "1", "-reconnect_streamed", "1", "-reconnect_delay_max", "10",
            "-i", quelle, "-map", $"0:{spuren.Video}"
        };
        if (spuren.Audio is { } a) args.AddRange(["-map", $"0:{a}"]);
        args.AddRange(await ArgumenteAsync(preset));
        if (maxSekunden > 0) args.AddRange(["-t", maxSekunden.ToString()]);
        args.AddRange(["-movflags", "+faststart", "-f", "mp4", "-progress", "pipe:1", ziel]);

        var psi = new ProcessStartInfo(ffmpeg)
        {
            CreateNoWindow = true,
            UseShellExecute = false,
            RedirectStandardOutput = true,
            RedirectStandardError = true
        };
        foreach (var x in args) psi.ArgumentList.Add(x);

        using var p = new Process { StartInfo = psi };
        var fehler = new Queue<string>();
        p.OutputDataReceived += (_, e) =>
        {
            if (e.Data is null || dauer <= 0) return;
            if (e.Data.StartsWith("out_time_us=") || e.Data.StartsWith("out_time_ms="))
            {
                if (long.TryParse(e.Data[(e.Data.IndexOf('=') + 1)..], out var us))
                    fortschritt(Math.Min(1, us / 1_000_000.0 / dauer));
            }
        };
        p.ErrorDataReceived += (_, e) =>
        {
            if (e.Data is null) return;
            lock (fehler)
            {
                fehler.Enqueue(e.Data);
                while (fehler.Count > 3) fehler.Dequeue();
            }
        };
        p.Start();
        p.BeginOutputReadLine();
        p.BeginErrorReadLine();
        try
        {
            await p.WaitForExitAsync(abbruch);
        }
        catch (OperationCanceledException)
        {
            try { p.Kill(entireProcessTree: true); } catch { /* schon beendet */ }
            throw;
        }
        if (p.ExitCode != 0)
        {
            string meldung;
            lock (fehler) meldung = string.Join("\n", fehler);
            throw new FFmpegFehler(meldung.Length > 0 ? meldung : $"ffmpeg ist mit Fehler {p.ExitCode} beendet.");
        }
    }
}
