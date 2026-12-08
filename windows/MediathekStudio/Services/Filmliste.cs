using System.Globalization;
using System.Text.Json;
using MediathekStudio.Models;
using SharpCompress.Compressors.Xz;

namespace MediathekStudio.Services;

/// <summary>Lädt die MediathekView-Filmliste, entpackt und liest sie.</summary>
public static class Filmliste
{
    public const string ListenUrl = "https://liste.mediathekview.de/Filmliste-akt.xz";
    /// <summary>Nach dieser Zeit wird die Liste neu geladen.</summary>
    public static readonly TimeSpan Gueltigkeit = TimeSpan.FromHours(3);

    public static readonly HttpClient Http = ErzeugeClient();

    private static HttpClient ErzeugeClient()
    {
        var c = new HttpClient { Timeout = TimeSpan.FromMinutes(10) };
        c.DefaultRequestHeaders.UserAgent.ParseAdd("MediathekStudio/0.3 (Windows)");
        return c;
    }

    public static string CacheDatei => Path.Combine(Pfade.Cache, "Filmliste-akt.xz");

    public static DateTime? Stand => File.Exists(CacheDatei) ? File.GetLastWriteTime(CacheDatei) : null;

    public static async Task<List<Film>> LadenAsync(bool erzwingen, IProgress<string> status, CancellationToken abbruch = default)
    {
        var datei = CacheDatei;
        var veraltet = !File.Exists(datei) || DateTime.Now - File.GetLastWriteTime(datei) > Gueltigkeit;
        if (erzwingen || veraltet)
        {
            status.Report("Filmliste wird heruntergeladen …");
            var temp = datei + ".tmp";
            using (var antwort = await Http.GetAsync(ListenUrl, HttpCompletionOption.ResponseHeadersRead, abbruch))
            {
                antwort.EnsureSuccessStatusCode();
                await using var quelle = await antwort.Content.ReadAsStreamAsync(abbruch);
                await using var ziel = File.Create(temp);
                await quelle.CopyToAsync(ziel, abbruch);
            }
            File.Move(temp, datei, overwrite: true);
        }

        status.Report("Filmliste wird gelesen …");
        return await Task.Run(() =>
        {
            using var fs = File.OpenRead(datei);
            using var xz = new XZStream(fs);
            return Parsen(xz, abbruch);
        }, abbruch);
    }

    /// <summary>
    /// Die Liste ist kein normales JSON-Objekt: jeder Film steht in einem eigenen Schlüssel "X"
    /// (der Schlüssel wiederholt sich). Leere Felder für Sender und Thema bedeuten „wie beim vorigen Film“.
    /// Gelesen wird stückweise, damit nie die ganze Liste im Speicher liegt.
    /// </summary>
    public static List<Film> Parsen(Stream eingabe, CancellationToken abbruch)
    {
        var filme = new List<Film>(750_000);
        var puffer = new byte[1 << 20];
        var laenge = 0;
        var ende = false;
        var zustand = new JsonReaderState(new JsonReaderOptions { AllowTrailingCommas = true });

        var naechsterIstX = false;
        var imArray = false;
        var felder = new List<string>(24);
        string letzterSender = "", letztesThema = "";

        while (true)
        {
            if (!ende)
            {
                if (laenge == puffer.Length) Array.Resize(ref puffer, puffer.Length * 2);
                var gelesen = eingabe.Read(puffer, laenge, puffer.Length - laenge);
                if (gelesen == 0) ende = true;
                laenge += gelesen;
            }

            var reader = new Utf8JsonReader(puffer.AsSpan(0, laenge), ende, zustand);
            while (reader.Read())
            {
                switch (reader.TokenType)
                {
                    case JsonTokenType.PropertyName:
                        naechsterIstX = reader.ValueTextEquals("X"u8);
                        break;
                    case JsonTokenType.StartArray:
                        if (naechsterIstX) { imArray = true; felder.Clear(); }
                        naechsterIstX = false;
                        break;
                    case JsonTokenType.String:
                        if (imArray) felder.Add(reader.GetString() ?? "");
                        break;
                    case JsonTokenType.EndArray:
                        if (imArray)
                        {
                            imArray = false;
                            if (felder.Count >= 16)
                            {
                                var sender = felder[0].Length > 0 ? felder[0] : letzterSender;
                                var thema = felder[1].Length > 0 ? felder[1] : letztesThema;
                                letzterSender = sender;
                                letztesThema = thema;
                                filme.Add(BaueFilm(filme.Count, felder, sender, thema));
                                if ((filme.Count & 0xFFFF) == 0) abbruch.ThrowIfCancellationRequested();
                            }
                        }
                        break;
                }
            }

            zustand = reader.CurrentState;
            var verbraucht = (int)reader.BytesConsumed;
            if (ende) break;
            // Unverbrauchten Rest an den Anfang schieben
            Buffer.BlockCopy(puffer, verbraucht, puffer, 0, laenge - verbraucht);
            laenge -= verbraucht;
        }
        return filme;
    }

    /// <summary>„123|endung“ → die ersten 123 Zeichen der Basis-URL + endung</summary>
    private static string? Zusammensetzen(string teil, string basis)
    {
        if (teil.Length == 0) return null;
        var strich = teil.IndexOf('|');
        if (strich < 0 || !int.TryParse(teil.AsSpan(0, strich), out var n)) return teil;
        if (n > basis.Length) return null;
        return basis[..n] + teil[(strich + 1)..];
    }

    private static int Sekunden(string hms)
    {
        var t = hms.Split(':');
        if (t.Length != 3) return 0;
        return int.TryParse(t[0], out var h) && int.TryParse(t[1], out var m) && int.TryParse(t[2], out var s)
            ? h * 3600 + m * 60 + s : 0;
    }

    private static Film BaueFilm(int id, List<string> f, string sender, string thema)
    {
        var url = f[8];
        DateTime? datum = null;
        if (f.Count > 16 && long.TryParse(f[16], out var sek) && sek > 0)
            datum = DateTimeOffset.FromUnixTimeSeconds(sek).LocalDateTime;
        else if (DateTime.TryParseExact(f[3], "dd.MM.yyyy", CultureInfo.InvariantCulture, DateTimeStyles.None, out var d))
            datum = d;

        return new Film(
            id: id,
            sender: sender,
            thema: thema,
            titel: f[2],
            datum: datum,
            dauer: Sekunden(f[5]),
            groesseMB: int.TryParse(f[6], out var mb) ? mb : 0,
            beschreibung: f[7],
            url: url,
            urlHD: Zusammensetzen(f[14], url),
            urlKlein: Zusammensetzen(f[12], url),
            website: f[9],
            geo: f.Count > 18 ? f[18] : "",
            istNeu: f.Count > 19 && f[19] == "true");
    }
}
