using System.Reflection;
using System.Text.Json;
using MediathekStudio.Models;

namespace MediathekStudio.Services;

public static class Pfade
{
    /// <summary>%APPDATA%\MediathekStudio – Einstellungen, gespeicherte Filter</summary>
    public static string Daten => Ordner(Environment.SpecialFolder.ApplicationData);
    /// <summary>%LOCALAPPDATA%\MediathekStudio – Filmliste, IMDb-Index</summary>
    public static string Cache => Ordner(Environment.SpecialFolder.LocalApplicationData);

    private static string Ordner(Environment.SpecialFolder f)
    {
        var p = Path.Combine(Environment.GetFolderPath(f), "MediathekStudio");
        Directory.CreateDirectory(p);
        return p;
    }

    public static string StandardZiel
    {
        get
        {
            // Downloads-Ordner des Benutzers
            var home = Environment.GetFolderPath(Environment.SpecialFolder.UserProfile);
            var dl = Path.Combine(home, "Downloads");
            return Directory.Exists(dl) ? dl : home;
        }
    }
}

public enum ExportPreset { Hevc1080, Hevc720, H264_1080, Original }

public static class ExportPresets
{
    public static string Name(ExportPreset p) => p switch
    {
        ExportPreset.Hevc1080 => "HEVC 1080p (empfohlen)",
        ExportPreset.Hevc720 => "HEVC 720p (platzsparend)",
        ExportPreset.H264_1080 => "H.264 1080p (kompatibel)",
        _ => "Original behalten"
    };

    public static string Beschreibung(ExportPreset p) => p switch
    {
        ExportPreset.Hevc1080 => "Volle HD-Qualität, etwa halb so groß wie das Original.",
        ExportPreset.Hevc720 => "Gut für Tablets und kleinere Fernseher, sehr platzsparend.",
        ExportPreset.H264_1080 => "Läuft auf jedem Gerät, Dateien sind größer.",
        _ => "Keine Umwandlung, nur in MP4 verpacken. Am schnellsten."
    };
}

/// <summary>Alle Einstellungen der App, gespeichert als JSON.</summary>
public sealed class Einstellungen
{
    public string Zielordner { get; set; } = "";
    public bool OrdnerJeFilm { get; set; } = true;
    public bool MetadatenSchreiben { get; set; } = true;
    public bool Vorschaubilder { get; set; } = true;
    public ExportPreset Preset { get; set; } = ExportPreset.Hevc1080;
    public bool ImdbAktiv { get; set; } = true;
    public int LaufzeitToleranz { get; set; } = 5;
    public string EigenerTmdbSchluessel { get; set; } = "";
    public string OmdbSchluessel { get; set; } = "";
    public bool EinrichtungFertig { get; set; }
    public List<GespeicherterFilter> Filter { get; set; } = [];
    /// <summary>Vom Nutzer ausgeblendete Sender</summary>
    public HashSet<string> AusgeblendeteSender { get; set; } = [];

    private static readonly string Datei = Path.Combine(Pfade.Daten, "einstellungen.json");
    private static readonly JsonSerializerOptions Optionen = new() { WriteIndented = true };

    public static Einstellungen Aktuell { get; } = Laden();

    private static Einstellungen Laden()
    {
        Einstellungen e;
        try
        {
            e = File.Exists(Datei)
                ? JsonSerializer.Deserialize<Einstellungen>(File.ReadAllText(Datei)) ?? new()
                : new();
        }
        catch
        {
            e = new();
        }
        if (string.IsNullOrWhiteSpace(e.Zielordner)) e.Zielordner = Pfade.StandardZiel;
        return e;
    }

    public void Speichern()
    {
        try { File.WriteAllText(Datei, JsonSerializer.Serialize(this, Optionen)); }
        catch { /* Einstellungen sind nicht lebenswichtig */ }
    }

    /// <summary>Eigener Schlüssel hat Vorrang, sonst der beim Bauen eingesetzte.</summary>
    public string TmdbSchluessel =>
        !string.IsNullOrWhiteSpace(EigenerTmdbSchluessel) ? EigenerTmdbSchluessel.Trim() : EingebauterTmdbSchluessel;

    public static string EingebauterTmdbSchluessel { get; } =
        typeof(Einstellungen).Assembly.GetCustomAttributes<AssemblyMetadataAttribute>()
            .FirstOrDefault(a => a.Key == "TmdbSchluessel")?.Value?.Trim() ?? "";
}
