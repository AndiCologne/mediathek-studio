using System.Globalization;
using System.Text.RegularExpressions;

namespace MediathekStudio.Models;

public enum Sprachfassung { Deutsch, Original }

/// <summary>Ein Eintrag aus der MediathekView-Filmliste.</summary>
public sealed class Film
{
    public required int Id { get; init; }
    public required string Sender { get; init; }
    public required string Thema { get; init; }
    public required string Titel { get; init; }
    public DateTime? Datum { get; init; }
    /// <summary>Sekunden</summary>
    public int Dauer { get; init; }
    public int GroesseMB { get; init; }
    public string Beschreibung { get; init; } = "";
    public required string Url { get; init; }
    public string? UrlHD { get; init; }
    public string? UrlKlein { get; init; }
    public string Website { get; init; } = "";
    public string Geo { get; init; } = "";
    public bool IstNeu { get; init; }

    // Einmal berechnet, damit das Filtern schnell bleibt.
    public string SuchText { get; }
    public bool IstSonderfassung { get; }
    public Sprachfassung Sprachfassung { get; }

    private static readonly string[] SonderMarken =
        ["hörfassung", "audiodeskription", "gebärdensprache", "klare sprache",
         "leichte sprache", "trailer", "making-of", "making of"];
    private static readonly HashSet<string> OriginalSender =
        ["ARTE.FR", "ARTE.EN", "ARTE.ES", "ARTE.IT", "ARTE.PL"];
    private static readonly string[] OriginalMarken =
        ["(ov)", " ov ", "originalfassung", "originalversion", "(omu)", " omu",
         "original mit untertitel", "(engl.", "english version", "version originale"];

    [System.Diagnostics.CodeAnalysis.SetsRequiredMembers]
    public Film(int id, string sender, string thema, string titel, DateTime? datum, int dauer,
                int groesseMB, string beschreibung, string url, string? urlHD, string? urlKlein,
                string website, string geo, bool istNeu)
    {
        Id = id; Sender = sender; Thema = thema; Titel = titel; Datum = datum; Dauer = dauer;
        GroesseMB = groesseMB; Beschreibung = beschreibung; Url = url; UrlHD = urlHD;
        UrlKlein = urlKlein; Website = website; Geo = geo; IstNeu = istNeu;

        var klein = (titel + " " + thema).ToLowerInvariant();
        SuchText = klein;
        IstSonderfassung = SonderMarken.Any(klein.Contains);
        Sprachfassung = OriginalSender.Contains(sender) || OriginalMarken.Any(klein.Contains)
            ? Sprachfassung.Original : Sprachfassung.Deutsch;
    }

    public string BesteUrl => UrlHD ?? Url;
    public int Minuten => Dauer / 60;
    public DateTime SortDatum => Datum ?? DateTime.MinValue;

    public string DauerText
    {
        get
        {
            if (Dauer <= 0) return "–";
            int h = Dauer / 3600, m = Dauer % 3600 / 60;
            return h > 0 ? $"{h}:{m:00} h" : $"{m} min";
        }
    }

    /// <summary>Titel ohne Zusätze wie „ - Spielfilm“ (für die IMDb-Suche).</summary>
    public string BereinigterTitel
    {
        get
        {
            var t = Titel;
            foreach (var trenner in new[] { " | ", " - ", " – " })
            {
                var i = t.IndexOf(trenner, StringComparison.Ordinal);
                if (i >= 0) t = t[..i];
            }
            t = Regex.Replace(t, @"(\s*\([^)]*\)\s*)+$", "");
            return t.Trim();
        }
    }

    private static readonly Regex JahrRegex = new(@"\b(19[1-9]\d|20[0-4]\d)\b", RegexOptions.Compiled);

    /// <summary>Jahreszahlen aus der Beschreibung, z. B. „USA 1998“.</summary>
    public HashSet<int> JahreInBeschreibung =>
        JahrRegex.Matches(Beschreibung).Select(m => int.Parse(m.Value, CultureInfo.InvariantCulture)).ToHashSet();

    /// <summary>Titel ohne „ - Spielfilm, USA 2016“ oder „(mit Untertitel)“.</summary>
    public string AnzeigeTitel => TitelHilfe.AnzeigeTitel(Titel);

    public EpisodenInfo Episode => TitelHilfe.Episode(Titel, Thema);
}

public enum SenderGruppe { ARD, ZDF, Partnersender, DrittePrograme, Weitere }

public static class SenderGruppen
{
    public static string Name(SenderGruppe g) => g switch
    {
        SenderGruppe.ARD => "ARD",
        SenderGruppe.ZDF => "ZDF",
        SenderGruppe.Partnersender => "Partnersender",
        SenderGruppe.DrittePrograme => "Dritte Programme",
        _ => "Weitere"
    };

    public static SenderGruppe Gruppe(string sender) => sender switch
    {
        "ARD" or "ARD-alpha" or "ONE" or "tagesschau24" or "Das Erste" => SenderGruppe.ARD,
        "ZDF" or "ZDFneo" or "ZDFinfo" or "ZDF-tivi" or "ZDFtivi" => SenderGruppe.ZDF,
        "3Sat" or "KiKA" or "PHOENIX" or "Funk.net" or "DW" => SenderGruppe.Partnersender,
        "BR" or "HR" or "MDR" or "NDR" or "RBB" or "SR" or "SWR" or "WDR" or "Radio Bremen TV" => SenderGruppe.DrittePrograme,
        _ => sender.StartsWith("ARTE", StringComparison.Ordinal) ? SenderGruppe.Partnersender : SenderGruppe.Weitere
    };
}

/// <summary>Eine Zeile der Tabelle: Film plus IMDb-Treffer.</summary>
public sealed class FilmZeile
{
    public FilmZeile(Film film, ImdbTitel? imdb) { Film = film; Imdb = imdb; }

    public Film Film { get; }
    public ImdbTitel? Imdb { get; }
    /// <summary>Dieselbe Sendung von anderen Sendern oder in anderer Fassung</summary>
    public List<Film> Alternativen { get; } = [];

    public bool IstSerie => Imdb?.IstSerie ?? false;

    // Für Anzeige und Sortierung in der Tabelle
    public string SortTitel => IstSerie ? Film.Thema + " " + Film.Titel : Film.Titel;
    public string Sender => Film.Sender;
    public DateTime SortDatum => Film.SortDatum;
    public int Dauer => Film.Dauer;
    public float Wertung => Imdb?.Wertung ?? -1;
    public string WertungText => Imdb is null ? "–" : Imdb.Wertung.ToString("0.0", CultureInfo.GetCultureInfo("de-DE"));
    public string DatumText => Film.Datum?.ToString("dd.MM.yyyy") ?? "–";
    public string DauerText => Film.DauerText;

    public string AnzeigeTitel => IstSerie ? $"{Film.Thema} – {Film.Episode.Titel}" : Film.AnzeigeTitel;

    public string AnzeigeUnterzeile
    {
        get
        {
            string text;
            if (IstSerie)
            {
                var n = Film.Episode.NummerText;
                text = n.Length == 0 ? "Serie" : n;
            }
            else if (Imdb is { Jahr: > 0 })
            {
                text = string.Join(" · ", new[] { Imdb.Jahr.ToString() }.Concat(Imdb.GenresDeutsch.Take(2)));
            }
            else
            {
                text = Film.Thema;
            }
            if (Alternativen.Count > 0) text += $" · {Alternativen.Count + 1} Quellen";
            return text;
        }
    }
}
