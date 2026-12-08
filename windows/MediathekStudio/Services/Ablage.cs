using System.Security;
using System.Text;
using MediathekStudio.Models;

namespace MediathekStudio.Services;

/// <summary>Wo eine Sendung landet. Aufbau wie bei Plex, Jellyfin, Kodi und Infuse:
/// Filme:  Ziel\Titel (Jahr)\Titel (Jahr).mp4
/// Serien: Ziel\Serie\Season 01\Serie - S01E26 - Folgentitel.mp4</summary>
public sealed record Ablageort(string Ordner, string Name, string PosterDatei, string FanartDatei, string? SerienOrdner)
{
    public string Video => Path.Combine(Ordner, Name + ".mp4");
    public string Teil => Path.Combine(Ordner, Name + ".teil.mp4");
    public string Nfo => Path.Combine(Ordner, Name + ".nfo");
}

public static class Ablage
{
    private static bool IstSerie(ImdbTitel? imdb) => imdb?.IstSerie ?? false;

    public static string Name(Film film, ImdbTitel? imdb)
    {
        if (IstSerie(imdb))
        {
            var serie = Dateiname(film.Thema);
            var ep = film.Episode;
            return ep.Kuerzel is { } k ? Dateiname($"{serie} - {k} - {ep.Titel}") : Dateiname($"{serie} - {ep.Titel}");
        }
        var titel = film.AnzeigeTitel;
        return imdb is { Jahr: > 0 } ? Dateiname($"{titel} ({imdb.Jahr})") : Dateiname(titel);
    }

    public static Ablageort Ort(Film film, ImdbTitel? imdb, string basis, bool eigenerOrdner)
    {
        var name = Name(film, imdb);
        if (IstSerie(imdb))
        {
            var serie = Path.Combine(basis, Dateiname(film.Thema));
            var ordner = film.Episode.Staffel is { } s ? Path.Combine(serie, $"Season {s:00}") : serie;
            return new Ablageort(ordner, name, Path.Combine(serie, "poster.jpg"), Path.Combine(serie, "fanart.jpg"), serie);
        }
        var o = eigenerOrdner ? Path.Combine(basis, name) : basis;
        return new Ablageort(o, name,
            Path.Combine(o, eigenerOrdner ? "poster.jpg" : name + "-poster.jpg"),
            Path.Combine(o, eigenerOrdner ? "fanart.jpg" : name + "-fanart.jpg"), null);
    }

    /// <summary>Entfernt Zeichen, die unter Windows, auf dem Mac oder einem NAS stören.</summary>
    public static string Dateiname(string s)
    {
        var sb = new StringBuilder(s.Length);
        foreach (var c in s)
            sb.Append("/\\:*?\"<>|".Contains(c) || char.IsControl(c) ? ' ' : c);
        var t = System.Text.RegularExpressions.Regex.Replace(sb.ToString(), @"\s{2,}", " ").Trim(' ', '.');
        if (t.Length > 120) t = t[..120].Trim();
        return t.Length == 0 ? "Film" : t;
    }

    private static string X(string s) => SecurityElement.Escape(s) ?? "";

    private static IEnumerable<string> Bewertung(ImdbTitel imdb) =>
    [
        $"  <uniqueid type=\"imdb\" default=\"true\">{imdb.Tconst}</uniqueid>",
        "  <ratings>",
        "    <rating name=\"imdb\" max=\"10\" default=\"true\">",
        $"      <value>{imdb.Wertung.ToString("0.0", System.Globalization.CultureInfo.InvariantCulture)}</value>",
        $"      <votes>{imdb.Stimmen}</votes>",
        "    </rating>",
        "  </ratings>"
    ];

    /// <summary>NFO-Datei im Kodi-Format (auch Jellyfin, Emby, Infuse, Plex mit Agent).</summary>
    public static string Nfo(Film film, ImdbTitel? imdb)
    {
        var serie = IstSerie(imdb);
        var wurzel = serie ? "episodedetails" : "movie";
        var z = new List<string> { "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>", $"<{wurzel}>" };
        if (serie)
        {
            var ep = film.Episode;
            z.Add($"  <title>{X(ep.Titel)}</title>");
            z.Add($"  <showtitle>{X(film.Thema)}</showtitle>");
            if (ep.Staffel is { } s) z.Add($"  <season>{s}</season>");
            if (ep.Folge is { } f) z.Add($"  <episode>{f}</episode>");
        }
        else
        {
            z.Add($"  <title>{X(film.AnzeigeTitel)}</title>");
            if (imdb is not null)
            {
                z.Add($"  <originaltitle>{X(imdb.Titel)}</originaltitle>");
                if (imdb.Jahr > 0) z.Add($"  <year>{imdb.Jahr}</year>");
            }
        }
        z.Add($"  <plot>{X(film.Beschreibung)}</plot>");
        z.Add($"  <runtime>{film.Minuten}</runtime>");
        z.Add($"  <studio>{X(film.Sender)}</studio>");
        if (film.Datum is { } d) z.Add($"  <aired>{d:yyyy-MM-dd}</aired>");
        if (imdb is not null)
        {
            foreach (var g in imdb.GenresDeutsch) z.Add($"  <genre>{X(g)}</genre>");
            if (!serie) z.AddRange(Bewertung(imdb));
        }
        z.Add($"</{wurzel}>");
        return string.Join("\n", z) + "\n";
    }

    public static string SerienNfo(Film film, ImdbTitel imdb)
    {
        var z = new List<string>
        {
            "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>", "<tvshow>",
            $"  <title>{X(film.Thema)}</title>",
            $"  <originaltitle>{X(imdb.Titel)}</originaltitle>"
        };
        if (imdb.Jahr > 0) z.Add($"  <year>{imdb.Jahr}</year>");
        foreach (var g in imdb.GenresDeutsch) z.Add($"  <genre>{X(g)}</genre>");
        z.AddRange(Bewertung(imdb));
        z.Add("</tvshow>");
        return string.Join("\n", z) + "\n";
    }

    /// <summary>Schreibt NFO, Kinoposter und Hintergrund – oder das Vorschaubild der Sendung.</summary>
    public static async Task MetadatenSchreibenAsync(Film film, ImdbTitel? imdb, Ablageort ort)
    {
        await File.WriteAllTextAsync(ort.Nfo, Nfo(film, imdb), new UTF8Encoding(false));
        if (ort.SerienOrdner is { } serie && imdb is not null)
        {
            var datei = Path.Combine(serie, "tvshow.nfo");
            if (!File.Exists(datei)) await File.WriteAllTextAsync(datei, SerienNfo(film, imdb), new UTF8Encoding(false));
        }

        var bilder = imdb is not null ? await Bilder.FuerAsync(imdb) : new FilmBilder(null, null);
        if (!File.Exists(ort.PosterDatei) && bilder.Poster is { } p && await Bilder.DatenAsync(p) is { } pd)
            await File.WriteAllBytesAsync(ort.PosterDatei, pd);
        if (!File.Exists(ort.FanartDatei) && bilder.Hintergrund is { } h && await Bilder.DatenAsync(h) is { } hd)
            await File.WriteAllBytesAsync(ort.FanartDatei, hd);

        // Ohne Kinobilder: Vorschaubild der Sendung als Hintergrund
        if (!File.Exists(ort.FanartDatei) && Einstellungen.Aktuell.Vorschaubilder
            && await Bilder.VorschauAsync(film.Website) is { } v && await Bilder.DatenAsync(v) is { } vd)
            await File.WriteAllBytesAsync(ort.FanartDatei, vd);
    }
}
