using System.Collections.ObjectModel;
using System.ComponentModel;
using System.Diagnostics;
using System.Runtime.CompilerServices;
using Avalonia.Threading;
using MediathekStudio.Models;

namespace MediathekStudio.Services;

public enum AuftragsStatus { Wartet, Vorbereiten, Laeuft, Metadaten, Fertig, Vorhanden, Fehler, Abgebrochen }

public sealed class DownloadAuftrag : INotifyPropertyChanged
{
    public DownloadAuftrag(FilmZeile zeile, bool ueberschreiben = false)
    {
        Film = zeile.Film;
        Imdb = zeile.Imdb;
        Ueberschreiben = ueberschreiben;
        Name = Ablage.Name(Film, Imdb);
    }

    public Film Film { get; }
    public ImdbTitel? Imdb { get; }
    public bool Ueberschreiben { get; }
    public string Name { get; }

    private AuftragsStatus _status = AuftragsStatus.Wartet;
    public AuftragsStatus Status
    {
        get => _status;
        set { _status = value; Melden(); Melden(nameof(Text)); Melden(nameof(Offen)); Melden(nameof(Laeuft)); Melden(nameof(KannErneut)); Melden(nameof(IstFertig)); }
    }

    private double _fortschritt;
    public double Fortschritt
    {
        get => _fortschritt;
        set { _fortschritt = value; Melden(); Melden(nameof(Text)); }
    }

    private string _fehler = "";
    public string Fehler { get => _fehler; set { _fehler = value; Melden(); Melden(nameof(Text)); } }

    public string? Ziel { get; set; }

    public bool Offen => Status is AuftragsStatus.Wartet or AuftragsStatus.Vorbereiten or AuftragsStatus.Laeuft or AuftragsStatus.Metadaten;
    public bool Laeuft => Status == AuftragsStatus.Laeuft;
    public bool KannErneut => Status is AuftragsStatus.Fehler or AuftragsStatus.Abgebrochen;
    public bool IstFertig => Status is AuftragsStatus.Fertig or AuftragsStatus.Vorhanden;

    public string Text => Status switch
    {
        AuftragsStatus.Wartet => "Wartet",
        AuftragsStatus.Vorbereiten => "Quelle wird geprüft …",
        AuftragsStatus.Laeuft => $"Wird geladen und umgewandelt – {(int)(Fortschritt * 100)} %",
        AuftragsStatus.Metadaten => "Poster und Infos werden gespeichert …",
        AuftragsStatus.Fertig => "Fertig",
        AuftragsStatus.Vorhanden => "War schon vorhanden",
        AuftragsStatus.Fehler => Fehler,
        _ => "Abgebrochen"
    };

    internal CancellationTokenSource? Abbruch { get; set; }

    public event PropertyChangedEventHandler? PropertyChanged;
    private void Melden([CallerMemberName] string? name = null) =>
        PropertyChanged?.Invoke(this, new PropertyChangedEventArgs(name));
}

/// <summary>Warteschlange: herunterladen, umwandeln, Metadaten schreiben – ein Film nach dem anderen.</summary>
public sealed class DownloadDienst : INotifyPropertyChanged
{
    public ObservableCollection<DownloadAuftrag> Auftraege { get; } = [];
    private bool _arbeitet;

    public int AnzahlOffen => Auftraege.Count(a => a.Offen);

    public bool IstInWarteschlange(int filmId) => Auftraege.Any(a => a.Film.Id == filmId && a.Offen);
    public bool IstFertig(int filmId) => Auftraege.Any(a => a.Film.Id == filmId && a.IstFertig);

    public event PropertyChangedEventHandler? PropertyChanged;
    private void Melden(string name) => PropertyChanged?.Invoke(this, new PropertyChangedEventArgs(name));

    public void Hinzufuegen(DownloadAuftrag a)
    {
        a.PropertyChanged += (_, e) => { if (e.PropertyName == nameof(DownloadAuftrag.Status)) Melden(nameof(AnzahlOffen)); };
        Auftraege.Add(a);
        Melden(nameof(AnzahlOffen));
        Starten();
    }

    public void Abbrechen(DownloadAuftrag a)
    {
        if (a.Abbruch is { } cts) cts.Cancel();
        else if (a.Status == AuftragsStatus.Wartet) a.Status = AuftragsStatus.Abgebrochen;
    }

    public void Erneut(DownloadAuftrag a)
    {
        a.Fehler = "";
        a.Status = AuftragsStatus.Wartet;
        Starten();
    }

    public void ErledigteEntfernen()
    {
        foreach (var a in Auftraege.Where(a => !a.Offen).ToList()) Auftraege.Remove(a);
        Melden(nameof(AnzahlOffen));
    }

    public static void ImExplorerZeigen(DownloadAuftrag a)
    {
        if (a.Ziel is null || !File.Exists(a.Ziel)) return;
        try { Process.Start("explorer.exe", $"/select,\"{a.Ziel}\""); } catch { /* egal */ }
    }

    private async void Starten()
    {
        if (_arbeitet) return;
        _arbeitet = true;
        try
        {
            while (Auftraege.FirstOrDefault(a => a.Status == AuftragsStatus.Wartet) is { } auftrag)
                await BearbeitenAsync(auftrag);
        }
        finally
        {
            _arbeitet = false;
        }
    }

    private static void AufUi(Action a) => Dispatcher.UIThread.Post(a);

    private async Task BearbeitenAsync(DownloadAuftrag a)
    {
        var e = Einstellungen.Aktuell;
        if (string.IsNullOrWhiteSpace(e.Zielordner))
        {
            a.Fehler = "Kein Zielordner gewählt – bitte in den Einstellungen festlegen.";
            a.Status = AuftragsStatus.Fehler;
            return;
        }
        if (!Directory.Exists(e.Zielordner))
        {
            a.Fehler = "Zielordner nicht erreichbar. Ist das Laufwerk bzw. die NAS verbunden?";
            a.Status = AuftragsStatus.Fehler;
            return;
        }

        var ort = Ablage.Ort(a.Film, a.Imdb, e.Zielordner, e.OrdnerJeFilm);
        if (!a.Ueberschreiben && File.Exists(ort.Video))
        {
            a.Ziel = ort.Video;
            a.Status = AuftragsStatus.Vorhanden;
            return;
        }

        using var cts = new CancellationTokenSource();
        a.Abbruch = cts;
        var leerenOrdnerEntfernen = e.OrdnerJeFilm || ort.SerienOrdner != null;
        try
        {
            Directory.CreateDirectory(ort.Ordner);
            a.Status = AuftragsStatus.Vorbereiten;
            var spuren = await FFmpeg.SpurenWaehlenAsync(a.Film.BesteUrl, cts.Token);

            a.Fortschritt = 0;
            a.Status = AuftragsStatus.Laeuft;
            var zuletzt = -1;
            await FFmpeg.UmwandelnAsync(a.Film.BesteUrl, ort.Teil, spuren, e.Preset, a.Film.Dauer,
                wert =>
                {
                    var prozent = (int)(wert * 100);
                    if (prozent == zuletzt) return;
                    zuletzt = prozent;
                    AufUi(() => a.Fortschritt = wert);
                }, cts.Token);

            File.Move(ort.Teil, ort.Video, overwrite: true);
            a.Ziel = ort.Video;

            if (e.MetadatenSchreiben)
            {
                a.Status = AuftragsStatus.Metadaten;
                try { await Ablage.MetadatenSchreibenAsync(a.Film, a.Imdb, ort); }
                catch { /* Film ist trotzdem fertig */ }
            }
            a.Status = AuftragsStatus.Fertig;
        }
        catch (OperationCanceledException)
        {
            Aufraeumen(ort, leerenOrdnerEntfernen);
            a.Status = AuftragsStatus.Abgebrochen;
        }
        catch (Exception ex)
        {
            Aufraeumen(ort, leerenOrdnerEntfernen);
            a.Fehler = ex.Message;
            a.Status = AuftragsStatus.Fehler;
        }
        finally
        {
            a.Abbruch = null;
        }
    }

    /// <summary>Halbfertige Datei und leeren Ordner entfernen.</summary>
    private static void Aufraeumen(Ablageort ort, bool ordnerEntfernen)
    {
        try { if (File.Exists(ort.Teil)) File.Delete(ort.Teil); } catch { /* egal */ }
        try
        {
            if (ordnerEntfernen && Directory.Exists(ort.Ordner) && !Directory.EnumerateFileSystemEntries(ort.Ordner).Any())
                Directory.Delete(ort.Ordner);
        }
        catch { /* egal */ }
    }
}
