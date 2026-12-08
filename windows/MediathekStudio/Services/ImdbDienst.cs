using System.Globalization;
using System.IO.Compression;
using MediathekStudio.Models;

namespace MediathekStudio.Services;

public sealed record ImdbStatus(string Text, double? Fortschritt);

/// <summary>Lädt die freien IMDb-Daten, baut einen kleinen Index und ordnet die Filme zu.</summary>
public static class ImdbDienst
{
    private static readonly string[] Quellen = ["title.ratings.tsv.gz", "title.basics.tsv.gz", "title.akas.tsv.gz"];
    private static readonly double[] Anteile = [0.02, 0.30, 0.68];
    private const string Basis = "https://datasets.imdbws.com/";
    private const int MindestStimmen = 250;
    private static readonly TimeSpan Gueltigkeit = TimeSpan.FromDays(7);

    private static string Ordner
    {
        get
        {
            var o = Path.Combine(Pfade.Cache, "IMDb");
            Directory.CreateDirectory(o);
            return o;
        }
    }

    private static string IndexDatei => Path.Combine(Ordner, "index.bin");

    /// <summary>Index laden oder (wenn nötig) neu erstellen.</summary>
    public static async Task<ImdbIndex> VorbereitenAsync(ImdbIndex? vorhanden, bool erzwingen,
        IProgress<ImdbStatus> status, CancellationToken abbruch = default)
    {
        var index = vorhanden;
        if (index is null && !erzwingen)
        {
            status.Report(new("Bewertungen werden gelesen …", null));
            index = await Task.Run(() => ImdbIndex.Laden(IndexDatei), abbruch);
        }
        if (!erzwingen && index is not null && DateTime.Now - index.Stand < Gueltigkeit) return index;

        try
        {
            var bisher = 0.0;
            for (var n = 0; n < Quellen.Length; n++)
            {
                var start = bisher;
                var anteil = Anteile[n];
                var text = $"Bewertungen werden heruntergeladen ({n + 1} von {Quellen.Length}) …";
                status.Report(new(text, start * 0.85));
                await HerunterladenAsync(Basis + Quellen[n], Path.Combine(Ordner, Quellen[n]),
                    wert => status.Report(new(text, (start + anteil * wert) * 0.85)), abbruch);
                bisher += anteil;
            }

            status.Report(new("Bewertungen werden aufbereitet …", 0.85));
            var neu = await Task.Run(() => Bauen(schritt => status.Report(new("Bewertungen werden aufbereitet …", 0.85 + 0.05 * schritt)), abbruch), abbruch);
            neu.Speichern(IndexDatei);
            foreach (var q in Quellen)
                try { File.Delete(Path.Combine(Ordner, q)); } catch { /* egal */ }
            return neu;
        }
        catch when (index is not null && !abbruch.IsCancellationRequested)
        {
            // Alter Index ist besser als keiner
            return index;
        }
    }

    private static async Task HerunterladenAsync(string url, string ziel, Action<double> fortschritt, CancellationToken abbruch)
    {
        using var antwort = await Filmliste.Http.GetAsync(url, HttpCompletionOption.ResponseHeadersRead, abbruch);
        antwort.EnsureSuccessStatusCode();
        var gesamt = antwort.Content.Headers.ContentLength ?? 0;
        var temp = ziel + ".tmp";
        await using (var quelle = await antwort.Content.ReadAsStreamAsync(abbruch))
        await using (var datei = File.Create(temp))
        {
            var puffer = new byte[1 << 16];
            long geschrieben = 0;
            var zuletzt = -1;
            int n;
            while ((n = await quelle.ReadAsync(puffer, abbruch)) > 0)
            {
                await datei.WriteAsync(puffer.AsMemory(0, n), abbruch);
                geschrieben += n;
                if (gesamt > 0)
                {
                    var prozent = (int)(geschrieben * 100 / gesamt);
                    if (prozent != zuletzt) { zuletzt = prozent; fortschritt(prozent / 100.0); }
                }
            }
        }
        File.Move(temp, ziel, overwrite: true);
    }

    // MARK: Index bauen

    private static IEnumerable<string> Zeilen(string datei)
    {
        using var fs = File.OpenRead(datei);
        using var gz = new GZipStream(fs, CompressionMode.Decompress);
        using var r = new StreamReader(gz, bufferSize: 1 << 16);
        r.ReadLine(); // Kopfzeile
        string? zeile;
        while ((zeile = r.ReadLine()) != null) yield return zeile;
    }

    private static int? TtId(ReadOnlySpan<char> s)
    {
        if (s.Length < 3 || s[0] != 't' || s[1] != 't') return null;
        return int.TryParse(s[2..], NumberStyles.None, CultureInfo.InvariantCulture, out var id) ? id : null;
    }

    private static ImdbIndex Bauen(Action<int> schrittFertig, CancellationToken abbruch)
    {
        // 1. Bewertungen
        var bewertungen = new Dictionary<int, (float Wertung, int Stimmen)>();
        foreach (var z in Zeilen(Path.Combine(Ordner, Quellen[0])))
        {
            var f = z.Split('\t');
            if (f.Length < 3 || TtId(f[0]) is not { } id) continue;
            if (!int.TryParse(f[2], out var stimmen) || stimmen < MindestStimmen) continue;
            bewertungen[id] = (float.TryParse(f[1], NumberStyles.Float, CultureInfo.InvariantCulture, out var w) ? w : 0, stimmen);
        }
        schrittFertig(1);

        // 2. Grunddaten
        var index = new ImdbIndex();
        var position = new Dictionary<int, int>();
        var genreCache = new Dictionary<string, string>(StringComparer.Ordinal);
        var zaehler = 0;
        foreach (var z in Zeilen(Path.Combine(Ordner, Quellen[1])))
        {
            if ((++zaehler & 0xFFFF) == 0) abbruch.ThrowIfCancellationRequested();
            var tab = z.IndexOf('\t');
            if (tab < 0 || TtId(z.AsSpan(0, tab)) is not { } id || !bewertungen.TryGetValue(id, out var bew)) continue;
            var f = z.Split('\t');
            if (f.Length < 9) continue;
            byte typ;
            switch (f[1])
            {
                case "movie": typ = 0; break;
                case "tvMovie": typ = 1; break;
                case "tvSeries": typ = 2; break;
                case "tvMiniSeries": typ = 3; break;
                default: continue;
            }
            if (f[4] != "0") continue; // keine Erwachsenen-Titel
            string[] genres = f[8] == "\\N" ? [] : f[8].Split(',').Select(g => genreCache.TryGetValue(g, out var c) ? c : genreCache[g] = g).ToArray();
            var pos = index.Titel.Count;
            index.Titel.Add(new ImdbTitel
            {
                Id = id,
                Typ = typ,
                Jahr = short.TryParse(f[5], out var j) ? j : (short)0,
                Laufzeit = short.TryParse(f[7], out var l) ? l : (short)0,
                Wertung = bew.Wertung,
                Stimmen = bew.Stimmen,
                Genres = genres,
                Titel = f[2]
            });
            position[id] = pos;
            index.Eintragen(f[2], pos);
            if (f[3] != f[2]) index.Eintragen(f[3], pos);
        }
        schrittFertig(2);

        // 3. Deutsche Titel
        zaehler = 0;
        foreach (var z in Zeilen(Path.Combine(Ordner, Quellen[2])))
        {
            if ((++zaehler & 0xFFFF) == 0) abbruch.ThrowIfCancellationRequested();
            var tab = z.IndexOf('\t');
            if (tab < 0 || TtId(z.AsSpan(0, tab)) is not { } id || !position.TryGetValue(id, out var pos)) continue;
            var f = z.Split('\t');
            if (f.Length < 5) continue;
            if (f[3] is "DE" or "AT" || f[4] == "de") index.Eintragen(f[2], pos);
        }
        schrittFertig(3);
        index.Stand = DateTime.Now;
        return index;
    }

    // MARK: Zuordnung

    private static readonly HashSet<string> KeineSerie = ["News", "Talk-Show", "Game-Show", "Reality-TV"];

    public static Dictionary<int, ImdbTitel> Zuordnen(IReadOnlyList<Film> filme, ImdbIndex index, int toleranz)
    {
        var ergebnis = new Dictionary<int, ImdbTitel>();
        var serienCache = new Dictionary<string, ImdbTitel?>(StringComparer.Ordinal);

        foreach (var film in filme)
        {
            if (film.Dauer < 15 * 60 || film.IstSonderfassung) continue;
            if (Spielfilm(film, index, toleranz) is { } t)
            {
                ergebnis[film.Id] = t;
                continue;
            }
            if (film.Dauer < 20 * 60) continue;
            if (!serienCache.TryGetValue(film.Thema, out var serie))
            {
                serie = SerieZumThema(film.Thema, index);
                serienCache[film.Thema] = serie;
            }
            if (serie is not null) ergebnis[film.Id] = serie;
        }
        return ergebnis;
    }

    private static ImdbTitel? Spielfilm(Film film, ImdbIndex index, int toleranz)
    {
        if (film.Dauer < 45 * 60) return null;
        var varianten = new HashSet<string>(new[] { film.Titel, film.BereinigterTitel, film.AnzeigeTitel }.Select(ImdbIndex.Normalisieren));
        var gesehen = new HashSet<int>();
        var kandidaten = new List<ImdbTitel>();
        foreach (var v in varianten)
        {
            if (!index.Schluessel.TryGetValue(v, out var liste)) continue;
            foreach (var p in liste)
                if (gesehen.Add(p) && !index.Titel[p].IstSerie) kandidaten.Add(index.Titel[p]);
        }
        if (kandidaten.Count == 0) return null;

        var minuten = film.Dauer / 60.0;
        var passend = kandidaten.Where(k =>
        {
            if (k.Laufzeit <= 0) return kandidaten.Count == 1;
            // TV-Fassungen laufen oft etwa 4 % schneller
            return minuten >= k.Laufzeit * 0.96 - toleranz && minuten <= k.Laufzeit + toleranz;
        }).ToList();
        if (passend.Count == 0) return null;

        var jahre = film.JahreInBeschreibung;
        return passend.MaxBy(k =>
        {
            var jahrPasst = jahre.Contains(k.Jahr) || jahre.Contains(k.Jahr - 1) || jahre.Contains(k.Jahr + 1);
            return (jahrPasst ? 1_000_000_000L : 0L) + k.Stimmen;
        });
    }

    private static ImdbTitel? SerieZumThema(string thema, ImdbIndex index)
    {
        var key = ImdbIndex.Normalisieren(thema);
        if (key.Length == 0 || !index.Schluessel.TryGetValue(key, out var liste)) return null;
        return liste.Select(p => index.Titel[p])
            .Where(t => t.IstSerie && !t.Genres.Any(KeineSerie.Contains))
            .MaxBy(t => t.Stimmen);
    }
}
