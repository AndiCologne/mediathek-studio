using System.Collections.ObjectModel;
using System.ComponentModel;
using System.Runtime.CompilerServices;
using Avalonia.Media.Imaging;
using MediathekStudio.Models;
using MediathekStudio.Services;

namespace MediathekStudio.Views;

public abstract class Beobachtbar : INotifyPropertyChanged
{
    public event PropertyChangedEventHandler? PropertyChanged;
    protected void Melden([CallerMemberName] string? name = null) =>
        PropertyChanged?.Invoke(this, new PropertyChangedEventArgs(name));

    protected bool Setzen<T>(ref T feld, T wert, [CallerMemberName] string? name = null)
    {
        if (EqualityComparer<T>.Default.Equals(feld, wert)) return false;
        feld = wert;
        Melden(name);
        return true;
    }
}

/// <summary>Ein Eintrag der Seitenleiste (Überschrift oder auswählbarer Bereich).</summary>
public sealed class SeitenEintrag
{
    public required string Titel { get; init; }
    public string Symbol { get; init; } = "";
    public Bereich? Bereich { get; init; }
    public bool IstUeberschrift => Bereich is null;
    public bool Waehlbar => Bereich is not null;
    public string Zaehler { get; set; } = "";
    public bool IstAusgeblendet { get; init; }
    public bool IstSender => Bereich?.Art == BereichArt.Sender;
    public double Deckkraft => IstAusgeblendet ? 0.55 : 1;
    public string MenueText => IstAusgeblendet ? "Einblenden" : "Ausblenden";
}

public sealed class HauptModell : Beobachtbar
{
    public const int MaxZeilen = 3000;

    public Einstellungen Einstellungen => Einstellungen.Aktuell;
    public DownloadDienst Downloads { get; } = new();
    public bool KeineDownloads => Downloads.Auftraege.Count == 0;

    public HauptModell()
    {
        Downloads.Auftraege.CollectionChanged += (_, _) => Melden(nameof(KeineDownloads));
    }

    // MARK: Daten

    private List<Film> _filme = [];
    private Dictionary<int, ImdbTitel> _treffer = new();
    public ImdbIndex? ImdbIndex { get; private set; }
    public List<string> SenderListe { get; private set; } = [];

    // MARK: Seitenleiste

    public ObservableCollection<SeitenEintrag> Seitenleiste { get; } = [];

    private SeitenEintrag? _auswahlSeite;
    public SeitenEintrag? AuswahlSeite
    {
        get => _auswahlSeite;
        set
        {
            if (value is { Waehlbar: false }) return;
            if (!Setzen(ref _auswahlSeite, value) || value?.Bereich is null) return;
            Bereich = value.Bereich;
        }
    }

    private Bereich _bereich = new(BereichArt.Spielfilme);
    public Bereich Bereich
    {
        get => _bereich;
        private set
        {
            if (!Setzen(ref _bereich, value)) return;
            if (value.Art == BereichArt.Gespeichert && GespeicherterFilter is { } g) _filter = g.Filter.Kopie();
            Melden(nameof(Filter));
            Melden(nameof(ZeigeDownloads));
            Melden(nameof(ZeigeListe));
            Melden(nameof(Titel));
            Auswahl = null;
            NeuBerechnen();
        }
    }

    public bool ZeigeDownloads => Bereich.Art == BereichArt.Downloads;
    public bool ZeigeListe => !ZeigeDownloads;

    public GespeicherterFilter? GespeicherterFilter =>
        Bereich.FilterId is { } id ? Einstellungen.Filter.FirstOrDefault(f => f.Id == id) : null;

    public string Titel => GespeicherterFilter?.Name ?? Bereich.Titel;

    public void SeitenleisteAufbauen()
    {
        var gewaehlt = Bereich;
        Seitenleiste.Clear();
        Seitenleiste.Add(new SeitenEintrag { Titel = "Bibliothek" });
        Seitenleiste.Add(new SeitenEintrag { Titel = "Spielfilme", Symbol = "", Bereich = new(BereichArt.Spielfilme) });
        Seitenleiste.Add(new SeitenEintrag { Titel = "Serien", Symbol = "", Bereich = new(BereichArt.Serien) });
        Seitenleiste.Add(new SeitenEintrag { Titel = "Alle Sendungen", Symbol = "", Bereich = new(BereichArt.Alle) });
        Seitenleiste.Add(new SeitenEintrag { Titel = "Downloads", Symbol = "", Bereich = new(BereichArt.Downloads),
            Zaehler = Downloads.AnzahlOffen > 0 ? Downloads.AnzahlOffen.ToString() : "" });
        if (Einstellungen.Filter.Count > 0)
        {
            Seitenleiste.Add(new SeitenEintrag { Titel = "Meine Filter" });
            foreach (var f in Einstellungen.Filter)
                Seitenleiste.Add(new SeitenEintrag { Titel = f.Name, Symbol = "", Bereich = new(BereichArt.Gespeichert, FilterId: f.Id) });
        }
        var versteckt = Einstellungen.AusgeblendeteSender;
        foreach (var gruppe in Enum.GetValues<SenderGruppe>())
        {
            var sender = SenderListe.Where(s => SenderGruppen.Gruppe(s) == gruppe && !versteckt.Contains(s)).ToList();
            if (sender.Count == 0) continue;
            Seitenleiste.Add(new SeitenEintrag { Titel = SenderGruppen.Name(gruppe) });
            foreach (var s in sender)
                Seitenleiste.Add(new SeitenEintrag { Titel = s, Symbol = "", Bereich = new(BereichArt.Sender, s) });
        }
        var ausgeblendet = SenderListe.Where(versteckt.Contains).ToList();
        if (ausgeblendet.Count > 0)
        {
            Seitenleiste.Add(new SeitenEintrag { Titel = $"Ausgeblendet ({ausgeblendet.Count})" });
            foreach (var s in ausgeblendet)
                Seitenleiste.Add(new SeitenEintrag { Titel = s, Symbol = "\uED1A", Bereich = new(BereichArt.Sender, s), IstAusgeblendet = true });
        }
        _auswahlSeite = Seitenleiste.FirstOrDefault(e => e.Bereich == gewaehlt) ?? Seitenleiste[1];
        Melden(nameof(AuswahlSeite));
    }

    // MARK: Suche, Filter, Sortierung

    private string _suchtext = "";
    public string Suchtext
    {
        get => _suchtext;
        set { if (Setzen(ref _suchtext, value)) NeuBerechnen(); }
    }

    private FilmFilter _filter = new();
    public FilmFilter Filter
    {
        get => _filter;
        set
        {
            _filter = value;
            Melden();
            NeuBerechnen();
        }
    }

    public List<FilterTeil> FilterTeile => _filter.Zusammenfassung();
    public bool FilterAktiv => _filter.IstAktiv;

    public void FilterTeilEntfernen(string id)
    {
        var f = _filter.Kopie();
        f.Zuruecksetzen(id);
        Filter = f;
    }

    private string _sortSpalte = "Datum";
    private bool _absteigend = true;

    public void Sortieren(string spalte)
    {
        if (_sortSpalte == spalte) _absteigend = !_absteigend;
        else { _sortSpalte = spalte; _absteigend = spalte is "Datum" or "IMDb"; }
        NeuBerechnen();
    }

    // MARK: Ergebnis

    private List<FilmZeile> _zeilen = [];
    public List<FilmZeile> Zeilen { get => _zeilen; private set => Setzen(ref _zeilen, value); }

    private int _treffer_gesamt;
    public string TrefferText => _treffer_gesamt > MaxZeilen
        ? $"{_treffer_gesamt:N0} Treffer, die ersten {MaxZeilen:N0} werden gezeigt"
        : $"{_treffer_gesamt:N0} Treffer";

    private bool _rechnet;
    public bool Rechnet { get => _rechnet; private set => Setzen(ref _rechnet, value); }

    private string? _leerText;
    /// <summary>Hinweis, wenn die Liste leer ist (sonst null).</summary>
    public string? LeerText { get => _leerText; private set { Setzen(ref _leerText, value); Melden(nameof(IstLeer)); } }
    public bool IstLeer => _leerText is not null;

    private CancellationTokenSource? _berechnung;

    public async void NeuBerechnen()
    {
        Melden(nameof(FilterTeile));
        Melden(nameof(FilterAktiv));
        _berechnung?.Cancel();
        var cts = _berechnung = new CancellationTokenSource();
        try
        {
            await Task.Delay(120, cts.Token);
            Rechnet = true;
            var filme = _filme; var treffer = _treffer; var bereich = Bereich; var such = Suchtext;
            var filter = _filter; var spalte = _sortSpalte; var ab = _absteigend;
            var versteckt = new HashSet<string>(Einstellungen.AusgeblendeteSender);
            var (liste, gesamt) = await Task.Run(() =>
            {
                var e = FilmAuswahl.Anwenden(filme, treffer, bereich, such, filter, cts.Token, versteckt);
                IEnumerable<FilmZeile> s = spalte switch
                {
                    "Titel" => ab ? e.OrderByDescending(z => z.SortTitel, StringComparer.CurrentCulture) : e.OrderBy(z => z.SortTitel, StringComparer.CurrentCulture),
                    "IMDb" => ab ? e.OrderByDescending(z => z.Wertung) : e.OrderBy(z => z.Wertung),
                    "Sender" => ab ? e.OrderByDescending(z => z.Sender) : e.OrderBy(z => z.Sender),
                    "Dauer" => ab ? e.OrderByDescending(z => z.Dauer) : e.OrderBy(z => z.Dauer),
                    _ => ab ? e.OrderByDescending(z => z.SortDatum) : e.OrderBy(z => z.SortDatum)
                };
                return (s.Take(MaxZeilen).ToList(), e.Count);
            }, cts.Token);
            if (cts.IsCancellationRequested) return;
            _treffer_gesamt = gesamt;
            Zeilen = liste;
            Melden(nameof(TrefferText));
            Rechnet = false;
            LeerText = liste.Count > 0 || _filme.Count == 0 ? null
                : Suchtext.Length > 0 ? $"Nichts gefunden für „{Suchtext}“."
                : (Bereich.Art == BereichArt.Serien || _filter.Art == InhaltsArt.Serien) && _treffer.Count == 0
                    ? "Serien erscheinen, sobald die Bewertungsdaten (IMDb) geladen sind."
                : ImdbLaedt && _filter.ImdbMindestWertung > 0
                    ? "Die IMDb-Filter greifen, sobald die Bewertungen geladen sind."
                : "Kein Eintrag passt zu den Filtern.";
        }
        catch (OperationCanceledException) { }
    }

    // MARK: Laden

    private string _status = "";
    public string Status { get => _status; private set => Setzen(ref _status, value); }

    private bool _listeLaedt;
    public bool ListeLaedt { get => _listeLaedt; private set => Setzen(ref _listeLaedt, value); }

    private string? _listeFehler;
    public string? ListeFehler { get => _listeFehler; private set => Setzen(ref _listeFehler, value); }

    public string ListenStand => Filmliste.Stand is { } s ? $"Filmliste vom {s:dd.MM.yyyy, HH:mm}" : "";

    private string _imdbText = "";
    public string ImdbText { get => _imdbText; private set => Setzen(ref _imdbText, value); }

    private double? _imdbFortschritt;
    public double? ImdbFortschritt
    {
        get => _imdbFortschritt;
        private set { Setzen(ref _imdbFortschritt, value); Melden(nameof(ImdbProzent)); Melden(nameof(ImdbHatFortschritt)); }
    }
    public double ImdbProzent => (_imdbFortschritt ?? 0) * 100;
    public bool ImdbHatFortschritt => _imdbFortschritt is not null;

    private bool _imdbLaedt;
    public bool ImdbLaedt { get => _imdbLaedt; private set => Setzen(ref _imdbLaedt, value); }

    public int AnzahlFilme => _filme.Count;

    public async Task ListeLadenAsync(bool erzwingen)
    {
        if (ListeLaedt) return;
        ListeLaedt = true;
        ListeFehler = null;
        try
        {
            _filme = await Filmliste.LadenAsync(erzwingen, new Progress<string>(t => Status = t));
            SenderListe = _filme.Select(f => f.Sender).Distinct().OrderBy(s => s, StringComparer.CurrentCultureIgnoreCase).ToList();
            SeitenleisteAufbauen();
            Melden(nameof(ListenStand));
            Melden(nameof(AnzahlFilme));
            await ZuordnenAsync();
            NeuBerechnen();
        }
        catch (Exception ex)
        {
            ListeFehler = "Filmliste nicht verfügbar: " + ex.Message;
        }
        finally
        {
            ListeLaedt = false;
            Status = "";
        }
    }

    public async Task ImdbVorbereitenAsync(bool erzwingen)
    {
        if (ImdbLaedt) return;
        if (!Einstellungen.ImdbAktiv) { ImdbText = "IMDb-Bewertungen sind ausgeschaltet."; return; }
        ImdbLaedt = true;
        try
        {
            ImdbIndex = await ImdbDienst.VorbereitenAsync(ImdbIndex, erzwingen, new Progress<ImdbStatus>(s =>
            {
                ImdbText = s.Text;
                ImdbFortschritt = s.Fortschritt;
            }));
            ImdbText = $"IMDb-Daten vom {ImdbIndex.Stand:dd.MM.yyyy}";
            Melden(nameof(ImdbIndex));
            await ZuordnenAsync();
            NeuBerechnen();
        }
        catch (Exception ex)
        {
            ImdbText = "IMDb: " + ex.Message;
        }
        finally
        {
            ImdbLaedt = false;
            ImdbFortschritt = null;
        }
    }

    private async Task ZuordnenAsync()
    {
        if (ImdbIndex is not { } index || _filme.Count == 0 || !Einstellungen.ImdbAktiv) return;
        var filme = _filme;
        var toleranz = Einstellungen.LaufzeitToleranz;
        _treffer = await Task.Run(() => ImdbDienst.Zuordnen(filme, index, toleranz));
    }

    // MARK: Auswahl und Detail

    private FilmZeile? _auswahl;
    public FilmZeile? Auswahl
    {
        get => _auswahl;
        set
        {
            if (!Setzen(ref _auswahl, value)) return;
            Melden(nameof(HatAuswahl));
            DetailLaden();
        }
    }
    public bool HatAuswahl => _auswahl is not null;

    private Bitmap? _poster, _hintergrund;
    public Bitmap? Poster { get => _poster; private set { Setzen(ref _poster, value); Melden(nameof(HatPoster)); Melden(nameof(KeinPoster)); } }
    public Bitmap? Hintergrund { get => _hintergrund; private set { Setzen(ref _hintergrund, value); Melden(nameof(HatHintergrund)); } }
    public bool HatPoster => _poster is not null;
    public bool KeinPoster => _poster is null;
    public bool HatHintergrund => _hintergrund is not null;

    private OmdbDaten? _omdb;
    public OmdbDaten? Omdb { get => _omdb; private set => Setzen(ref _omdb, value); }

    private Sendungsseite.Ergebnis _seite = Sendungsseite.Ergebnis.Unbekannt;
    private string _seitenUrl = "";
    public bool SeiteWeg => _seite == Sendungsseite.Ergebnis.Weg;
    public string SeitenKnopf => SeiteWeg && _auswahl is { } z
        ? $"Bei {Sendungsseite.Suche(z.Film, SuchTitel(z)).Name} suchen" : "Sendungsseite";

    private static string SuchTitel(FilmZeile z) => z.IstSerie ? z.Film.Thema : z.Film.AnzeigeTitel;

    public void SendungsseiteOeffnen()
    {
        if (_auswahl is not { } z) return;
        if (SeiteWeg) Sendungsseite.Oeffnen(Sendungsseite.Suche(z.Film, SuchTitel(z)).Url);
        else if (_seitenUrl.Length > 0) Sendungsseite.Oeffnen(_seitenUrl);
        else if (z.Film.Website.Length > 0) Sendungsseite.Oeffnen(z.Film.Website);
    }

    private int _detailNummer;

    private async void DetailLaden()
    {
        var nummer = ++_detailNummer;
        Poster = null; Hintergrund = null; Omdb = null;
        _seite = Sendungsseite.Ergebnis.Unbekannt; _seitenUrl = "";
        Melden(nameof(SeiteWeg)); Melden(nameof(SeitenKnopf));
        Melden(nameof(DownloadHinweis));
        if (_auswahl is not { } z) return;

        var seitenAufgabe = Sendungsseite.PruefenAsync(z.Film.Website);

        if (z.Imdb is { } imdb)
        {
            var b = await Bilder.FuerAsync(imdb);
            if (nummer != _detailNummer) return;
            if (b.Poster is { } p && await Bilder.DatenAsync(p) is { } pd && nummer == _detailNummer) Poster = Bild(pd);
            if (b.Hintergrund is { } h && await Bilder.DatenAsync(h) is { } hd && nummer == _detailNummer) Hintergrund = Bild(hd);
        }
        if (Hintergrund is null && Einstellungen.Vorschaubilder
            && await Bilder.VorschauAsync(z.Film.Website) is { } v && await Bilder.DatenAsync(v) is { } vd
            && nummer == _detailNummer)
            Hintergrund = Bild(vd);

        if (z.Imdb is { IstSerie: false } m && Einstellungen.OmdbSchluessel.Length > 0)
        {
            var o = await Bilder.OmdbAsync(m.Tconst);
            if (nummer == _detailNummer) Omdb = o;
        }

        var (status, url) = await seitenAufgabe;
        if (nummer != _detailNummer) return;
        _seite = status; _seitenUrl = url;
        Melden(nameof(SeiteWeg)); Melden(nameof(SeitenKnopf));
    }

    private static Bitmap? Bild(byte[] daten)
    {
        try { return new Bitmap(new MemoryStream(daten)); }
        catch { return null; }
    }

    public string DownloadHinweis => _auswahl is not { } z ? ""
        : Downloads.IstInWarteschlange(z.Film.Id) ? "In der Warteschlange"
        : Downloads.IstFertig(z.Film.Id) ? "Geladen"
        : "";

    public void DownloadHinweisAktualisieren() => Melden(nameof(DownloadHinweis));

    /// <summary>Sender aus- oder einblenden.</summary>
    public void SenderUmschalten(string sender, bool sichtbar)
    {
        if (sichtbar) Einstellungen.AusgeblendeteSender.Remove(sender);
        else Einstellungen.AusgeblendeteSender.Add(sender);
        Einstellungen.Speichern();
        SeitenleisteAufbauen();
        NeuBerechnen();
    }

    /// <summary>Nach dem Schließen der Einstellungen: Anzeige auffrischen.</summary>
    public void Melden_Einstellungen()
    {
        Melden(nameof(Einstellungen));
        SeitenleisteAufbauen();
        if (!Einstellungen.ImdbAktiv)
        {
            _treffer = new();
            ImdbText = "IMDb-Bewertungen sind ausgeschaltet.";
        }
        NeuBerechnen();
    }

    public void SeitenleisteZaehlerAktualisieren()
    {
        // Downloads-Zähler in der Seitenleiste
        var eintrag = Seitenleiste.FirstOrDefault(e => e.Bereich?.Art == BereichArt.Downloads);
        if (eintrag is null) return;
        var neu = Downloads.AnzahlOffen > 0 ? Downloads.AnzahlOffen.ToString() : "";
        if (eintrag.Zaehler == neu) return;
        SeitenleisteAufbauen();
    }
}
