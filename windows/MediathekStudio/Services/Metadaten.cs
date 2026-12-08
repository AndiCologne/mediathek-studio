using System.Collections.Concurrent;
using System.Diagnostics;
using System.Net;
using System.Text.Json;
using System.Text.RegularExpressions;
using MediathekStudio.Models;

namespace MediathekStudio.Services;

public sealed record FilmBilder(string? Poster, string? Hintergrund);

public sealed record OmdbDaten(string? RottenTomatoes, string? Metacritic, string? Regie, string? Darsteller, string? Auszeichnungen, string? Poster);

/// <summary>Kinoposter und Hintergründe (TMDB, ersatzweise OMDb), Vorschaubilder und Bild-Cache.</summary>
public static class Bilder
{
    private static readonly ConcurrentDictionary<int, FilmBilder> TmdbCache = new();
    private static readonly ConcurrentDictionary<string, OmdbDaten?> OmdbCache = new();
    private static readonly ConcurrentDictionary<string, string?> VorschauCache = new();
    private static readonly ConcurrentDictionary<string, byte[]> BildCache = new();

    private static HttpClient Http => Filmliste.Http;

    public static async Task<FilmBilder> FuerAsync(ImdbTitel imdb)
    {
        if (TmdbCache.TryGetValue(imdb.Id, out var bekannt)) return bekannt;
        var e = Einstellungen.Aktuell;
        var ergebnis = new FilmBilder(null, null);
        if (e.TmdbSchluessel.Length > 0) ergebnis = await TmdbAsync(imdb, e.TmdbSchluessel);
        if (ergebnis.Poster is null && e.OmdbSchluessel.Length > 0 && await OmdbAsync(imdb.Tconst) is { Poster: { } p })
            ergebnis = ergebnis with { Poster = p };
        TmdbCache[imdb.Id] = ergebnis;
        return ergebnis;
    }

    private static async Task<FilmBilder> TmdbAsync(ImdbTitel imdb, string schluessel)
    {
        try
        {
            var istToken = schluessel.Length > 40;
            var url = $"https://api.themoviedb.org/3/find/{imdb.Tconst}?external_source=imdb_id&language=de-DE";
            if (!istToken) url += "&api_key=" + Uri.EscapeDataString(schluessel);
            using var anfrage = new HttpRequestMessage(HttpMethod.Get, url);
            if (istToken) anfrage.Headers.Authorization = new("Bearer", schluessel);
            using var antwort = await Http.SendAsync(anfrage);
            if (!antwort.IsSuccessStatusCode) return new(null, null);
            using var doc = JsonDocument.Parse(await antwort.Content.ReadAsStringAsync());
            JsonElement? eintrag = null;
            var reihenfolge = imdb.IstSerie ? new[] { "tv_results", "movie_results" } : new[] { "movie_results", "tv_results" };
            foreach (var feld in reihenfolge)
            {
                if (doc.RootElement.TryGetProperty(feld, out var arr) && arr.GetArrayLength() > 0)
                {
                    eintrag = arr[0];
                    break;
                }
            }
            if (eintrag is not { } e) return new(null, null);
            static string? Bild(JsonElement e, string feld, string groesse) =>
                e.TryGetProperty(feld, out var p) && p.ValueKind == JsonValueKind.String && p.GetString() is { Length: > 0 } pfad
                    ? $"https://image.tmdb.org/t/p/{groesse}{pfad}" : null;
            return new(Bild(e, "poster_path", "w500"), Bild(e, "backdrop_path", "w1280"));
        }
        catch
        {
            return new(null, null);
        }
    }

    public static async Task<OmdbDaten?> OmdbAsync(string tconst)
    {
        var schluessel = Einstellungen.Aktuell.OmdbSchluessel.Trim();
        if (schluessel.Length == 0) return null;
        if (OmdbCache.TryGetValue(tconst, out var bekannt)) return bekannt;
        OmdbDaten? ergebnis = null;
        try
        {
            var json = await Http.GetStringAsync($"https://www.omdbapi.com/?i={tconst}&apikey={Uri.EscapeDataString(schluessel)}");
            using var doc = JsonDocument.Parse(json);
            var r = doc.RootElement;
            if (r.TryGetProperty("Response", out var ok) && ok.GetString() == "True")
            {
                string? Feld(string n) => r.TryGetProperty(n, out var v) && v.GetString() is { } s && s != "N/A" ? s : null;
                string? Bewertung(string quelle)
                {
                    if (!r.TryGetProperty("Ratings", out var arr)) return null;
                    foreach (var b in arr.EnumerateArray())
                        if (b.GetProperty("Source").GetString() == quelle) return b.GetProperty("Value").GetString();
                    return null;
                }
                ergebnis = new(Bewertung("Rotten Tomatoes"), Bewertung("Metacritic"), Feld("Director"), Feld("Actors"), Feld("Awards"), Feld("Poster"));
            }
        }
        catch { /* ohne OMDb geht es auch */ }
        OmdbCache[tconst] = ergebnis;
        return ergebnis;
    }

    /// <summary>Vorschaubild (og:image) der Sendungsseite.</summary>
    public static async Task<string?> VorschauAsync(string seite)
    {
        if (seite.Length == 0) return null;
        if (VorschauCache.TryGetValue(seite, out var bekannt)) return bekannt;
        string? ergebnis = null;
        try
        {
            using var cts = new CancellationTokenSource(TimeSpan.FromSeconds(10));
            var html = await Http.GetStringAsync(seite, cts.Token);
            if (html.Length > 500_000) html = html[..500_000];
            foreach (var muster in new[]
            {
                "<meta[^>]+property=[\"']og:image[\"'][^>]*content=[\"']([^\"']+)[\"']",
                "<meta[^>]+content=[\"']([^\"']+)[\"'][^>]*property=[\"']og:image[\"']",
                "<meta[^>]+name=[\"']twitter:image[\"'][^>]*content=[\"']([^\"']+)[\"']"
            })
            {
                var m = Regex.Match(html, muster, RegexOptions.IgnoreCase);
                if (!m.Success) continue;
                var adresse = WebUtility.HtmlDecode(m.Groups[1].Value);
                if (Uri.TryCreate(new Uri(seite), adresse, out var abs)) { ergebnis = abs.ToString(); break; }
            }
        }
        catch { /* kein Vorschaubild */ }
        VorschauCache[seite] = ergebnis;
        return ergebnis;
    }

    public static async Task<byte[]?> DatenAsync(string url)
    {
        if (BildCache.TryGetValue(url, out var d)) return d;
        try
        {
            var daten = await Http.GetByteArrayAsync(url);
            if (BildCache.Count > 80) BildCache.Clear();
            BildCache[url] = daten;
            return daten;
        }
        catch
        {
            return null;
        }
    }
}

/// <summary>Prüft, ob die Sendungsseite noch existiert. 3sat und arte löschen sie oft,
/// das Video bleibt aber abrufbar.</summary>
public static class Sendungsseite
{
    public enum Ergebnis { Unbekannt, Online, Weg }

    private static readonly ConcurrentDictionary<string, (Ergebnis, string)> Cache = new();

    public static async Task<(Ergebnis Status, string Url)> PruefenAsync(string adresse)
    {
        if (adresse.Length == 0) return (Ergebnis.Weg, "");
        if (Cache.TryGetValue(adresse, out var bekannt)) return bekannt;
        var url = adresse.StartsWith("http://", StringComparison.OrdinalIgnoreCase) ? "https://" + adresse[7..] : adresse;
        var ergebnis = (Ergebnis.Unbekannt, url);
        foreach (var methode in new[] { HttpMethod.Head, HttpMethod.Get })
        {
            try
            {
                using var cts = new CancellationTokenSource(TimeSpan.FromSeconds(8));
                using var anfrage = new HttpRequestMessage(methode, url);
                using var antwort = await Filmliste.Http.SendAsync(anfrage, HttpCompletionOption.ResponseHeadersRead, cts.Token);
                var code = (int)antwort.StatusCode;
                if (code is 405 or 501) continue;
                if (code is >= 200 and < 400) ergebnis = (Ergebnis.Online, antwort.RequestMessage?.RequestUri?.ToString() ?? url);
                else if (code is 404 or 410) ergebnis = (Ergebnis.Weg, url);
                break;
            }
            catch
            {
                break;
            }
        }
        if (ergebnis.Item1 != Ergebnis.Unbekannt) Cache[adresse] = ergebnis;
        return ergebnis;
    }

    /// <summary>Suche in der Mediathek des Senders, falls die Seite nicht mehr existiert.</summary>
    public static (string Name, string Url) Suche(Film film, string titel)
    {
        var q = Uri.EscapeDataString(titel);
        var s = film.Sender;
        if (s == "3Sat") return ("3sat", $"https://www.3sat.de/suche?q={q}");
        if (s.StartsWith("ARTE", StringComparison.Ordinal))
        {
            var sprache = s switch { "ARTE.FR" => "fr", "ARTE.EN" => "en", _ => "de" };
            return ("arte", $"https://www.arte.tv/{sprache}/search/?q={q}");
        }
        if (s.StartsWith("ZDF", StringComparison.Ordinal) || s == "PHOENIX") return ("ZDF", $"https://www.zdf.de/suche?q={q}");
        if (s == "KiKA") return ("KiKA", $"https://www.kika.de/suche?q={q}");
        return ("ARD", $"https://www.ardmediathek.de/suche/{q}");
    }

    public static void Oeffnen(string url)
    {
        try { Process.Start(new ProcessStartInfo(url) { UseShellExecute = true }); }
        catch { /* kein Browser? */ }
    }
}
