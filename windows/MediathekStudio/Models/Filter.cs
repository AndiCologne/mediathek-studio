using System.Text.Json;

namespace MediathekStudio.Models;

public enum BereichArt { Spielfilme, Serien, Neu, Alle, Sender, Gespeichert, Downloads }

/// <summary>Was in der Seitenleiste ausgewählt ist.</summary>
public sealed record Bereich(BereichArt Art, string? Sender = null, Guid? FilterId = null)
{
    public string Titel => Art switch
    {
        BereichArt.Spielfilme => "Spielfilme",
        BereichArt.Serien => "Serien",
        BereichArt.Neu => "Neu",
        BereichArt.Alle => "Alle Sendungen",
        BereichArt.Sender => Sender ?? "",
        BereichArt.Downloads => "Downloads",
        _ => "Eigener Filter"
    };
}

public enum Zeitraum { Alle = 0, Tag = 1, Woche = 7, Monat = 30 }
public enum SprachFilter { Deutsch, Alle, Original }
public enum InhaltsArt { Alles, Spielfilme, Serien }

/// <summary>Alle Filtereinstellungen. Lässt sich als eigener Filter speichern.</summary>
public sealed class FilmFilter
{
    public InhaltsArt Art { get; set; } = InhaltsArt.Alles;
    /// <summary>Leer = alle Sender</summary>
    public HashSet<string> Sender { get; set; } = [];
    public SprachFilter Sprache { get; set; } = SprachFilter.Deutsch;
    public int MindestMinuten { get; set; }
    /// <summary>0 = keine Obergrenze</summary>
    public int HoechstMinuten { get; set; }
    public Zeitraum Zeitraum { get; set; } = Zeitraum.Alle;
    public bool SonderfassungenAusblenden { get; set; } = true;
    /// <summary>0 = egal</summary>
    public double ImdbMindestWertung { get; set; }
    public int ImdbMindestStimmen { get; set; }
    public bool NurMitImdb { get; set; }
    /// <summary>Leer = alle Genres (englische IMDb-Namen)</summary>
    public HashSet<string> Genres { get; set; } = [];

    public FilmFilter Kopie() => JsonSerializer.Deserialize<FilmFilter>(JsonSerializer.Serialize(this))!;

    /// <summary>Vergleich über die gespeicherte Form (Sender und Genres sortiert).</summary>
    public string Kennung => JsonSerializer.Serialize(new
    {
        Art, Sender = Sender.OrderBy(s => s).ToArray(), Sprache, MindestMinuten, HoechstMinuten, Zeitraum,
        SonderfassungenAusblenden, ImdbMindestWertung, ImdbMindestStimmen, NurMitImdb,
        Genres = Genres.OrderBy(s => s).ToArray()
    });

    public bool IstAktiv => Kennung != new FilmFilter().Kennung;

    /// <summary>Kurze Beschreibungen der aktiven Filter, für die Leiste über der Liste.</summary>
    public List<FilterTeil> Zusammenfassung()
    {
        var z = new List<FilterTeil>();
        if (Art != InhaltsArt.Alles) z.Add(new("art", Art == InhaltsArt.Spielfilme ? "Spielfilme" : "Serien"));
        if (Sender.Count > 0)
            z.Add(new("sender", Sender.Count <= 2 ? string.Join(", ", Sender.OrderBy(s => s)) : $"{Sender.Count} Sender"));
        if (Sprache != SprachFilter.Deutsch) z.Add(new("sprache", Sprache == SprachFilter.Alle ? "Alle Sprachen" : "Originalfassung"));
        if (MindestMinuten > 0 || HoechstMinuten > 0)
        {
            var text = (MindestMinuten > 0, HoechstMinuten > 0) switch
            {
                (true, true) => $"{MindestMinuten}–{HoechstMinuten} min",
                (true, false) => $"ab {MindestMinuten} min",
                _ => $"bis {HoechstMinuten} min"
            };
            z.Add(new("laenge", text));
        }
        if (Zeitraum != Zeitraum.Alle) z.Add(new("zeitraum", Zeitraum switch
        {
            Zeitraum.Tag => "Letzte 24 Stunden",
            Zeitraum.Woche => "Letzte 7 Tage",
            _ => "Letzte 30 Tage"
        }));
        if (ImdbMindestWertung > 0) z.Add(new("wertung", $"IMDb ab {ImdbMindestWertung:0.0}"));
        if (ImdbMindestStimmen > 0) z.Add(new("stimmen", $"ab {ImdbMindestStimmen:N0} Stimmen"));
        if (NurMitImdb) z.Add(new("nurImdb", "nur mit IMDb"));
        if (Genres.Count > 0)
        {
            var namen = Genres.Select(ImdbGenre.Deutsch).OrderBy(n => n).ToList();
            z.Add(new("genres", namen.Count <= 2 ? string.Join(", ", namen) : $"{namen.Count} Genres"));
        }
        if (!SonderfassungenAusblenden) z.Add(new("sonder", "mit Hörfassungen"));
        return z;
    }

    /// <summary>Setzt einen einzelnen Teil zurück (für das ✕ in der Filter-Leiste).</summary>
    public void Zuruecksetzen(string id)
    {
        switch (id)
        {
            case "art": Art = InhaltsArt.Alles; break;
            case "sender": Sender = []; break;
            case "sprache": Sprache = SprachFilter.Deutsch; break;
            case "laenge": MindestMinuten = 0; HoechstMinuten = 0; break;
            case "zeitraum": Zeitraum = Zeitraum.Alle; break;
            case "wertung": ImdbMindestWertung = 0; break;
            case "stimmen": ImdbMindestStimmen = 0; break;
            case "nurImdb": NurMitImdb = false; break;
            case "genres": Genres = []; break;
            case "sonder": SonderfassungenAusblenden = true; break;
        }
    }
}

public sealed record FilterTeil(string Id, string Text);

/// <summary>Ein gespeicherter Filter mit Namen.</summary>
public sealed class GespeicherterFilter
{
    public Guid Id { get; set; } = Guid.NewGuid();
    public string Name { get; set; } = "";
    public FilmFilter Filter { get; set; } = new();
}

/// <summary>Wendet Seitenleiste, Suche und Filter auf die Filmliste an.</summary>
public static class FilmAuswahl
{
    private const int SpielfilmMin = 70, SpielfilmMax = 240;

    private static bool PasstArt(InhaltsArt art, int minuten, ImdbTitel? treffer) => art switch
    {
        InhaltsArt.Spielfilme => minuten is >= SpielfilmMin and <= SpielfilmMax && !(treffer?.IstSerie ?? false),
        InhaltsArt.Serien => treffer?.IstSerie ?? false,
        _ => true
    };

    public static List<FilmZeile> Anwenden(IReadOnlyList<Film> filme, IReadOnlyDictionary<int, ImdbTitel> imdb,
        Bereich bereich, string suchtext, FilmFilter filter, CancellationToken abbruch,
        IReadOnlySet<string>? ausgeblendet = null)
    {
        var begriffe = suchtext.ToLowerInvariant().Split(' ', StringSplitOptions.RemoveEmptyEntries);
        DateTime? grenze = filter.Zeitraum == Zeitraum.Alle ? null : DateTime.Now.AddDays(-(int)filter.Zeitraum);
        var imdbNoetig = filter.NurMitImdb || filter.ImdbMindestWertung > 0 || filter.ImdbMindestStimmen > 0 || filter.Genres.Count > 0;

        var ergebnis = new List<FilmZeile>();
        for (var n = 0; n < filme.Count; n++)
        {
            if ((n & 0x3FFF) == 0) abbruch.ThrowIfCancellationRequested();
            var f = filme[n];
            imdb.TryGetValue(f.Id, out var treffer);
            var minuten = f.Minuten;

            switch (bereich.Art)
            {
                case BereichArt.Spielfilme:
                    if (!PasstArt(InhaltsArt.Spielfilme, minuten, treffer)) continue;
                    break;
                case BereichArt.Serien:
                    if (!PasstArt(InhaltsArt.Serien, minuten, treffer)) continue;
                    break;
                case BereichArt.Neu:
                    if (!f.IstNeu) continue;
                    break;
                case BereichArt.Sender:
                    if (f.Sender != bereich.Sender) continue;
                    if (!PasstArt(filter.Art, minuten, treffer)) continue;
                    break;
                default:
                    if (!PasstArt(filter.Art, minuten, treffer)) continue;
                    break;
            }

            // Ausgeblendete Sender nur zeigen, wenn man den Sender direkt öffnet
            if (ausgeblendet is { Count: > 0 } && bereich.Art != BereichArt.Sender && ausgeblendet.Contains(f.Sender)) continue;
            if (filter.Sender.Count > 0 && !filter.Sender.Contains(f.Sender)) continue;
            if (minuten < filter.MindestMinuten) continue;
            if (filter.HoechstMinuten > 0 && minuten > filter.HoechstMinuten) continue;
            if (grenze is { } g && f.SortDatum < g) continue;
            if (filter.SonderfassungenAusblenden && f.IstSonderfassung) continue;
            if (filter.Sprache == SprachFilter.Deutsch && f.Sprachfassung != Sprachfassung.Deutsch) continue;
            if (filter.Sprache == SprachFilter.Original && f.Sprachfassung != Sprachfassung.Original) continue;
            if (imdbNoetig)
            {
                if (treffer is null) continue;
                if (treffer.Wertung < filter.ImdbMindestWertung) continue;
                if (treffer.Stimmen < filter.ImdbMindestStimmen) continue;
                if (filter.Genres.Count > 0 && !treffer.Genres.Any(filter.Genres.Contains)) continue;
            }
            if (begriffe.Length > 0 && begriffe.Any(b => !f.SuchText.Contains(b, StringComparison.Ordinal))) continue;
            ergebnis.Add(new FilmZeile(f, treffer));
        }
        return Zusammenfassen(ergebnis, abbruch);
    }

    /// <summary>Gleiche Sendungen werden eine Zeile; die beste Quelle steht vorne.</summary>
    private static List<FilmZeile> Zusammenfassen(List<FilmZeile> zeilen, CancellationToken abbruch)
    {
        var position = new Dictionary<string, int>(StringComparer.Ordinal);
        var ergebnis = new List<FilmZeile>(zeilen.Count);
        for (var n = 0; n < zeilen.Count; n++)
        {
            if ((n & 0x3FFF) == 0) abbruch.ThrowIfCancellationRequested();
            var z = zeilen[n];
            var key = Schluessel(z);
            if (!position.TryGetValue(key, out var i))
            {
                position[key] = ergebnis.Count;
                ergebnis.Add(z);
                continue;
            }
            if (Punkte(z.Film) > Punkte(ergebnis[i].Film))
            {
                var neu = new FilmZeile(z.Film, z.Imdb);
                neu.Alternativen.AddRange(ergebnis[i].Alternativen);
                neu.Alternativen.Add(ergebnis[i].Film);
                ergebnis[i] = neu;
            }
            else
            {
                ergebnis[i].Alternativen.Add(z.Film);
            }
        }
        return ergebnis;
    }

    private static string Schluessel(FilmZeile z)
    {
        if (z.Imdb is { IstSerie: false } m) return "m" + m.Id;
        var titel = z.Film.SuchText;
        if (titel.Contains('(')) titel = TitelHilfe.FassungRegex.Replace(titel, "");
        return $"t{titel}|{z.Film.Minuten / 4}";
    }

    private static int Punkte(Film f)
    {
        var p = 0;
        if (f.UrlHD != null) p += 8;
        if (!f.Titel.Contains("untertitel", StringComparison.OrdinalIgnoreCase)) p += 4;
        if (f.Geo.Length == 0 || f.Geo.Contains("DE")) p += 2;
        if (f.IstSonderfassung) p -= 10;
        return p;
    }
}
