using System.Text.RegularExpressions;

namespace MediathekStudio.Models;

/// <summary>Staffel, Folge und Folgentitel einer Serienfolge.</summary>
public sealed record EpisodenInfo(int? Staffel, int? Folge, string Titel)
{
    /// <summary>„Staffel 1 · Folge 26“, „Folge 20“ oder leer</summary>
    public string NummerText => (Staffel, Folge) switch
    {
        ({ } s, { } f) => $"Staffel {s} · Folge {f}",
        (null, { } f) => $"Folge {f}",
        ({ } s, null) => $"Staffel {s}",
        _ => ""
    };

    /// <summary>„S01E26“, „E20“ oder null</summary>
    public string? Kuerzel => (Staffel, Folge) switch
    {
        ({ } s, { } f) => $"S{s:00}E{f:00}",
        (null, { } f) => $"E{f:00}",
        _ => null
    };
}

public static class TitelHilfe
{
    private const string TrennerZeichen = " \t\r\n-–—|:,·";

    /// <summary>(mit Untertitel), (OV), (Audiodeskription) …</summary>
    public static readonly Regex FassungRegex = new(
        @"\s*\((?:mit |in |als )?(?:untertitel|ut|ov|omu|original\w*|audiodeskription|hörfassung|gebärdensprache|deutsche fassung|englische fassung|klare sprache|leichte sprache)[^)]*\)",
        RegexOptions.IgnoreCase | RegexOptions.Compiled);

    private static readonly Regex ZusatzRegex = new(
        @"^(?:(?:spiel|fernseh|kino|tv-?|kurz|dokumentar|fernsehspiel|liebes|familien|abenteuer|action|horror|kriminal)?film(?:e)?|fernsehspiel|thriller|komödie|tragikomödie|drama|krimi|western|science[- ]fiction|kinohighlight|spielfilm-highlight\w*|mediathek-tipp)\b",
        RegexOptions.IgnoreCase | RegexOptions.Compiled);

    private static readonly Regex LandJahrRegex = new(
        @"^[A-Za-zÄÖÜäöüß/ .,-]{2,40}\s(?:19|20)\d{2}$", RegexOptions.Compiled);

    private static readonly Regex LetzterTrenner = new(@"\s+[-–|]\s+(?!.*\s[-–|]\s)", RegexOptions.Compiled);

    private static readonly (Regex Regex, bool MitStaffel)[] FolgenMuster =
    [
        (new Regex(@"\(?\bS(\d{1,2})\s*[/|.]?\s*E(\d{1,3})\b\)?", RegexOptions.IgnoreCase | RegexOptions.Compiled), true),
        (new Regex(@"\(?\bStaffel\s*(\d{1,2})\s*[,/|-]?\s*(?:Folge|Episode|Teil)\s*(\d{1,3})\b\)?", RegexOptions.IgnoreCase | RegexOptions.Compiled), true),
        (new Regex(@"\(?\b(?:Folge|Episode)\s*(\d{1,3})\b(?:\s*/\s*\d{1,3})?\)?", RegexOptions.IgnoreCase | RegexOptions.Compiled), false),
        (new Regex(@"\((\d{1,3})\s*/\s*\d{1,3}\)", RegexOptions.Compiled), false),
        (new Regex(@"\((\d{1,3})\)", RegexOptions.Compiled), false),
    ];

    /// <summary>Ist das angehängte Stück nur ein Zusatz (Genre, Land/Jahr …)?</summary>
    public static bool IstZusatz(string s) => ZusatzRegex.IsMatch(s) || LandJahrRegex.IsMatch(s);

    public static string AnzeigeTitel(string titel)
    {
        var t = FassungRegex.Replace(titel, "");
        while (true)
        {
            var m = LetzterTrenner.Match(t);
            if (!m.Success) break;
            var rest = t[(m.Index + m.Length)..].Trim();
            if (!IstZusatz(rest)) break;
            t = t[..m.Index];
        }
        t = t.Trim(TrennerZeichen.ToCharArray());
        return t.Length == 0 ? titel : t;
    }

    public static EpisodenInfo Episode(string titel, string thema)
    {
        var rest = titel;
        int? staffel = null, folge = null;

        foreach (var (regex, mitStaffel) in FolgenMuster)
        {
            var m = regex.Match(rest);
            if (!m.Success) continue;
            if (mitStaffel)
            {
                staffel = int.Parse(m.Groups[1].Value);
                folge = int.Parse(m.Groups[2].Value);
            }
            else
            {
                folge = int.Parse(m.Groups[1].Value);
            }
            rest = rest[..m.Index] + " " + rest[(m.Index + m.Length)..];
            break;
        }

        // Seriennamen am Anfang oder Ende des Folgentitels entfernen
        if (thema.Length > 0)
        {
            var name = Regex.Escape(thema);
            rest = Regex.Replace(rest, @"^\s*" + name + @"\s*[-–|:·]?\s*", " ", RegexOptions.IgnoreCase);
            rest = Regex.Replace(rest, @"\s*[-–|:·]?\s*" + name + @"\s*$", " ", RegexOptions.IgnoreCase);
        }
        rest = FassungRegex.Replace(rest, "");
        rest = Regex.Replace(rest, @"\s{2,}", " ");
        rest = rest.Trim(TrennerZeichen.ToCharArray());

        if (rest.Length == 0)
            rest = folge is { } f ? $"Folge {f}" : titel;

        return new EpisodenInfo(staffel, folge, rest);
    }
}
