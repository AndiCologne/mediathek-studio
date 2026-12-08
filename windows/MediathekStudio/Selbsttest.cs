using System.Diagnostics;
using System.Text;
using Avalonia;
using Avalonia.Headless;
using Avalonia.Threading;
using MediathekStudio.Models;
using MediathekStudio.Services;
using MediathekStudio.Views;

namespace MediathekStudio;

/// <summary>
/// Läuft beim automatischen Bauen auf GitHub: MediathekStudio.exe --selbsttest ergebnis.txt
/// Prüft Filmliste, Titel-Erkennung, Hauptfenster und eine kurze Umwandlung mit ffmpeg.
/// </summary>
internal static class Selbsttest
{
    public static int Ausfuehren(string datei)
    {
        var log = new StringBuilder();
        void L(string s) { log.AppendLine(s); File.WriteAllText(datei, log.ToString()); }
        var fehler = 0;
        void Pruefe(bool ok, string was) { L((ok ? "OK    " : "FEHLER ") + was); if (!ok) fehler++; }

        try
        {
            // 1. Titel-Logik
            Pruefe(TitelHilfe.AnzeigeTitel("Swiss Army Man - Spielfilm, USA 2016") == "Swiss Army Man", "Titel ohne Zusatz");
            Pruefe(TitelHilfe.AnzeigeTitel("James Bond 007 - Spectre") == "James Bond 007 - Spectre", "Titel mit Bindestrich bleibt");
            Pruefe(TitelHilfe.AnzeigeTitel("Slumdog Millionär (mit Untertitel)") == "Slumdog Millionär", "Fassung entfernt");
            var ep = TitelHilfe.Episode("Haare? Hartmann! – Nord bei Nordwest (S01/E26)", "Nord bei Nordwest");
            Pruefe(ep is { Staffel: 1, Folge: 26, Titel: "Haare? Hartmann!" }, $"Serienfolge erkannt ({ep.NummerText}, {ep.Titel})");
            Pruefe(ImdbIndex.Normalisieren("Die Ärzte – Live!") == "die arzte live", "Normalisieren");

            // 2. Filmliste
            var sw = Stopwatch.StartNew();
            var filme = Task.Run(() => Filmliste.LadenAsync(true, new Progress<string>(_ => { }))).GetAwaiter().GetResult();
            L($"       Filmliste: {filme.Count:N0} Einträge in {sw.Elapsed.TotalSeconds:0} s");
            Pruefe(filme.Count > 100_000, "Filmliste gelesen");
            var sender = filme.Select(f => f.Sender).Distinct().OrderBy(s => s).ToList();
            L("       Sender: " + string.Join(", ", sender));
            Pruefe(sender.Contains("ARD") && sender.Contains("ZDF"), "ARD und ZDF vorhanden");
            var mitHd = filme.Count(f => f.UrlHD != null);
            Pruefe(mitHd > filme.Count / 4, $"HD-Adressen zusammengesetzt ({mitHd:N0})");

            var auswahl = FilmAuswahl.Anwenden(filme, new Dictionary<int, ImdbTitel>(), new Bereich(BereichArt.Spielfilme), "", new FilmFilter(), default);
            L($"       Spielfilme (ohne IMDb): {auswahl.Count:N0}");
            Pruefe(auswahl.Count > 500, "Spielfilm-Auswahl");
            foreach (var z in auswahl.Take(5)) L($"         {z.AnzeigeTitel} | {z.Sender} | {z.DauerText}");

            // 3. ffmpeg (vor den Fenstern, die den Hauptthread übernehmen): Spurwahl und 8 Sekunden Umwandlung
            var probe = auswahl.Select(z => z.Film).FirstOrDefault(f => f.UrlHD != null && f.Geo.Length == 0) ?? auswahl[0].Film;
            L($"       Testfilm: {probe.Titel} ({probe.Sender}) {probe.BesteUrl}");
            Pruefe(FFmpeg.Pfad("ffmpeg") != null, "ffmpeg mitgeliefert");
            var encoder = Task.Run(() => FFmpeg.EncoderAsync("hevc")).GetAwaiter().GetResult();
            L($"       Encoder: {encoder} ({FFmpeg.EncoderName(encoder)})");
            try
            {
                var spuren = Task.Run(() => FFmpeg.SpurenWaehlenAsync(probe.BesteUrl, default)).GetAwaiter().GetResult();
                L($"       Spuren: Video {spuren.Video}, Ton {spuren.Audio}");
                var ziel = Path.Combine(Path.GetTempPath(), "mediathek-test.mp4");
                Task.Run(() => FFmpeg.UmwandelnAsync(probe.BesteUrl, ziel, spuren, ExportPreset.Hevc1080, probe.Dauer, _ => { }, default, maxSekunden: 8))
                    .GetAwaiter().GetResult();
                var groesse = new FileInfo(ziel).Length;
                Pruefe(groesse > 50_000, $"Umwandlung ({groesse / 1024:N0} KB für 8 s)");
            }
            catch (Exception ex)
            {
                // Netzwerk oder Geo-Sperre auf dem Build-Rechner – kein harter Fehler
                L("WARNUNG Umwandlung: " + ex.Message);
            }
            // 4. Hauptfenster (unsichtbar)
            try
            {
                AppBuilder.Configure<App>().UseHeadless(new AvaloniaHeadlessPlatformOptions()).SetupWithoutStarting();
                var fenster = new MainWindow();
                fenster.Show();
                Dispatcher.UIThread.RunJobs();
                fenster.Close();
                Pruefe(true, "Hauptfenster lässt sich öffnen");
                var filter = new FilterFenster(new FilmFilter(), sender, ["Drama", "Comedy"], null, true);
                filter.Show(); Dispatcher.UIThread.RunJobs(); filter.Close();
                Pruefe(true, "Filterfenster lässt sich öffnen");
            }
            catch (Exception ex)
            {
                Pruefe(false, "Fenster: " + ex);
            }

        }
        catch (Exception ex)
        {
            Pruefe(false, "Abbruch: " + ex);
        }

        L(fehler == 0 ? "ALLES OK" : $"{fehler} FEHLER");
        return fehler == 0 ? 0 : 1;
    }
}
