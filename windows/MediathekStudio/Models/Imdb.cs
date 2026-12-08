using System.Globalization;
using System.Text;

namespace MediathekStudio.Models;

/// <summary>Ein Titel aus den IMDb-Daten (stark verkleinert).</summary>
public sealed class ImdbTitel
{
    public int Id { get; init; }
    /// <summary>0 Film, 1 TV-Film, 2 Serie, 3 Miniserie</summary>
    public byte Typ { get; init; }
    public short Jahr { get; init; }
    /// <summary>Minuten, 0 = unbekannt</summary>
    public short Laufzeit { get; init; }
    public float Wertung { get; init; }
    public int Stimmen { get; init; }
    public string[] Genres { get; init; } = [];
    public string Titel { get; init; } = "";

    public string Tconst => "tt" + Id.ToString("0000000", CultureInfo.InvariantCulture);
    public string Url => $"https://www.imdb.com/title/{Tconst}/";
    public bool IstSerie => Typ >= 2;
    public IEnumerable<string> GenresDeutsch => Genres.Select(ImdbGenre.Deutsch);

    public string StimmenText => Stimmen switch
    {
        >= 1_000_000 => (Stimmen / 1_000_000.0).ToString("0.0", CultureInfo.GetCultureInfo("de-DE")) + " Mio.",
        >= 1_000 => $"{Stimmen / 1000} Tsd.",
        _ => Stimmen.ToString()
    };

    public string TypText => Typ switch
    {
        0 => "Spielfilm",
        1 => "TV-Film",
        2 => "Serie",
        _ => "Miniserie"
    };
}

/// <summary>Gespeicherter Suchindex über die IMDb-Daten.</summary>
public sealed class ImdbIndex
{
    public List<ImdbTitel> Titel { get; } = [];
    /// <summary>normalisierter Titel → Positionen in <see cref="Titel"/></summary>
    public Dictionary<string, List<int>> Schluessel { get; } = new(StringComparer.Ordinal);
    public DateTime Stand { get; set; } = DateTime.Now;

    public IEnumerable<string> Genres =>
        Titel.SelectMany(t => t.Genres).Distinct().OrderBy(ImdbGenre.Deutsch, StringComparer.CurrentCulture);

    public void Eintragen(string name, int position)
    {
        var key = Normalisieren(name);
        if (key.Length == 0) return;
        if (!Schluessel.TryGetValue(key, out var liste))
        {
            liste = new List<int>(1);
            Schluessel[key] = liste;
        }
        if (!liste.Contains(position)) liste.Add(position);
    }

    /// <summary>Vereinheitlicht Titel: klein, ohne Akzente und Satzzeichen.</summary>
    public static string Normalisieren(string s)
    {
        var zerlegt = s.ToLowerInvariant().Normalize(NormalizationForm.FormD);
        var sb = new StringBuilder(zerlegt.Length);
        var leer = true;
        foreach (var c in zerlegt)
        {
            var kat = CharUnicodeInfo.GetUnicodeCategory(c);
            if (kat == UnicodeCategory.NonSpacingMark) continue;
            if (char.IsLetterOrDigit(c))
            {
                sb.Append(c);
                leer = false;
            }
            else if (!leer)
            {
                sb.Append(' ');
                leer = true;
            }
        }
        if (sb.Length > 0 && sb[^1] == ' ') sb.Length--;
        return sb.ToString();
    }

    // MARK: Speichern und Laden (kompaktes Binärformat)

    private const int FormatVersion = 1;

    public void Speichern(string datei)
    {
        var temp = datei + ".tmp";
        using (var fs = File.Create(temp))
        using (var w = new BinaryWriter(fs, Encoding.UTF8))
        {
            w.Write(FormatVersion);
            w.Write(Stand.ToBinary());
            w.Write(Titel.Count);
            foreach (var t in Titel)
            {
                w.Write(t.Id); w.Write(t.Typ); w.Write(t.Jahr); w.Write(t.Laufzeit);
                w.Write(t.Wertung); w.Write(t.Stimmen); w.Write(t.Titel);
                w.Write((byte)t.Genres.Length);
                foreach (var g in t.Genres) w.Write(g);
            }
            w.Write(Schluessel.Count);
            foreach (var (key, liste) in Schluessel)
            {
                w.Write(key);
                w.Write(liste.Count);
                foreach (var p in liste) w.Write(p);
            }
        }
        File.Move(temp, datei, overwrite: true);
    }

    public static ImdbIndex? Laden(string datei)
    {
        if (!File.Exists(datei)) return null;
        try
        {
            using var fs = File.OpenRead(datei);
            using var r = new BinaryReader(fs, Encoding.UTF8);
            if (r.ReadInt32() != FormatVersion) return null;
            var idx = new ImdbIndex { Stand = DateTime.FromBinary(r.ReadInt64()) };
            var anzahl = r.ReadInt32();
            idx.Titel.Capacity = anzahl;
            var genreCache = new Dictionary<string, string>(StringComparer.Ordinal);
            for (var i = 0; i < anzahl; i++)
            {
                var id = r.ReadInt32(); var typ = r.ReadByte(); var jahr = r.ReadInt16(); var lz = r.ReadInt16();
                var wertung = r.ReadSingle(); var stimmen = r.ReadInt32(); var titel = r.ReadString();
                var g = new string[r.ReadByte()];
                for (var k = 0; k < g.Length; k++)
                {
                    var name = r.ReadString();
                    if (!genreCache.TryGetValue(name, out var gemeinsam)) genreCache[name] = gemeinsam = name;
                    g[k] = gemeinsam;
                }
                idx.Titel.Add(new ImdbTitel { Id = id, Typ = typ, Jahr = jahr, Laufzeit = lz, Wertung = wertung, Stimmen = stimmen, Titel = titel, Genres = g });
            }
            var schluessel = r.ReadInt32();
            idx.Schluessel.EnsureCapacity(schluessel);
            for (var i = 0; i < schluessel; i++)
            {
                var key = r.ReadString();
                var n = r.ReadInt32();
                var liste = new List<int>(n);
                for (var k = 0; k < n; k++) liste.Add(r.ReadInt32());
                idx.Schluessel[key] = liste;
            }
            return idx;
        }
        catch
        {
            return null;
        }
    }
}

public static class ImdbGenre
{
    private static readonly Dictionary<string, string> Namen = new()
    {
        ["Action"] = "Action", ["Adult"] = "Erotik", ["Adventure"] = "Abenteuer", ["Animation"] = "Animation",
        ["Biography"] = "Biografie", ["Comedy"] = "Komödie", ["Crime"] = "Krimi", ["Documentary"] = "Dokumentation",
        ["Drama"] = "Drama", ["Family"] = "Familie", ["Fantasy"] = "Fantasy", ["Film-Noir"] = "Film noir",
        ["Game-Show"] = "Spielshow", ["History"] = "Historie", ["Horror"] = "Horror", ["Music"] = "Musik",
        ["Musical"] = "Musical", ["Mystery"] = "Mystery", ["News"] = "Nachrichten", ["Reality-TV"] = "Reality-TV",
        ["Romance"] = "Liebesfilm", ["Sci-Fi"] = "Science-Fiction", ["Short"] = "Kurzfilm", ["Sport"] = "Sport",
        ["Talk-Show"] = "Talkshow", ["Thriller"] = "Thriller", ["War"] = "Kriegsfilm", ["Western"] = "Western"
    };

    public static string Deutsch(string g) => Namen.TryGetValue(g, out var d) ? d : g;
}
