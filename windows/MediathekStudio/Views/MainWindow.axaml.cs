using System.ComponentModel;
using Avalonia.Controls;
using Avalonia.Input;
using Avalonia.Interactivity;
using Avalonia.Media;
using MediathekStudio.Models;
using MediathekStudio.Services;

namespace MediathekStudio.Views;

public partial class MainWindow : Window
{
    private readonly HauptModell _m = new();

    public MainWindow()
    {
        InitializeComponent();
        DataContext = _m;
        _m.SeitenleisteAufbauen();
        _m.PropertyChanged += ModellGeaendert;
        _m.Downloads.PropertyChanged += (_, _) =>
        {
            _m.SeitenleisteZaehlerAktualisieren();
            _m.DownloadHinweisAktualisieren();
        };
        Opened += async (_, _) => await StartenAsync();
    }

    private async Task StartenAsync()
    {
        var liste = _m.ListeLadenAsync(false);
        var imdb = _m.ImdbVorbereitenAsync(false);
        if (!Einstellungen.Aktuell.EinrichtungFertig)
        {
            await new WillkommenFenster(_m).ShowDialog(this);
            Einstellungen.Aktuell.EinrichtungFertig = true;
            Einstellungen.Aktuell.Speichern();
        }
        await Task.WhenAll(liste, imdb);
    }

    // MARK: Detailbereich

    private void ModellGeaendert(object? sender, PropertyChangedEventArgs e)
    {
        if (e.PropertyName is nameof(HauptModell.Auswahl) or nameof(HauptModell.Omdb)) DetailsAufbauen();
    }

    private static IBrush FarbVerlauf(string titel)
    {
        unchecked
        {
            ulong h = 5381;
            foreach (var c in titel) h = h * 33 + c;
            var ton = h % 360 / 360.0;
            return new LinearGradientBrush
            {
                StartPoint = new Avalonia.RelativePoint(0, 0, Avalonia.RelativeUnit.Relative),
                EndPoint = new Avalonia.RelativePoint(1, 1, Avalonia.RelativeUnit.Relative),
                GradientStops =
                {
                    new GradientStop(HsvFarbe(ton, 0.55, 0.6), 0),
                    new GradientStop(HsvFarbe((ton + 0.12) % 1, 0.7, 0.22), 1)
                }
            };
        }
    }

    private static Color HsvFarbe(double h, double s, double v) => HsvColor.ToRgb(h * 360, s, v);

    private void DetailsAufbauen()
    {
        Infos.Children.Clear();
        Infos.RowDefinitions.Clear();
        if (_m.Auswahl is not { } z) return;

        var verlauf = FarbVerlauf(z.AnzeigeTitel);
        Verlauf.Background = verlauf;
        PosterVerlauf.Background = verlauf;

        ImdbZeile.Text = z.Imdb is { } i
            ? string.Join(" · ", new[] { i.TypText, i.Jahr > 0 ? i.Jahr.ToString() : "", string.Join(", ", i.GenresDeutsch) }.Where(t => t.Length > 0))
            : "";

        var zeilen = new List<(string, string)>
        {
            ("Sender", z.Film.Sender)
        };
        if (z.Alternativen.Count > 0)
            zeilen.Add(("Auch bei", string.Join(", ", z.Alternativen.Select(a => $"{a.Sender} ({a.Datum:dd.MM.yyyy})"))));
        if (z.Film.Titel != z.AnzeigeTitel) zeilen.Add(("Originaltitel", z.Film.Titel));
        zeilen.Add(("Gesendet", z.Film.Datum?.ToString("dd.MM.yyyy, HH:mm") + " Uhr"));
        zeilen.Add(("Dauer", z.Film.DauerText));
        zeilen.Add(("Fassung", z.Film.Sprachfassung == Sprachfassung.Deutsch ? "Deutsch" : "Originalfassung"));
        zeilen.Add(("Qualität", z.Film.UrlHD != null ? "HD verfügbar" : "Standard"));
        if (_m.Omdb is { } o)
        {
            if (o.Regie is { } r) zeilen.Add(("Regie", r));
            if (o.Darsteller is { } d) zeilen.Add(("Darsteller", d));
            if (o.Auszeichnungen is { } a) zeilen.Add(("Auszeichnungen", a));
        }
        if (z.Film.Geo.Length > 0) zeilen.Add(("Verfügbar in", z.Film.Geo));

        for (var n = 0; n < zeilen.Count; n++)
        {
            Infos.RowDefinitions.Add(new RowDefinition(GridLength.Auto));
            var name = new TextBlock { Text = zeilen[n].Item1, Opacity = 0.6, Margin = new(0, 2, 12, 2), HorizontalAlignment = Avalonia.Layout.HorizontalAlignment.Right };
            var wert = new SelectableTextBlock { Text = zeilen[n].Item2, TextWrapping = TextWrapping.Wrap, Margin = new(0, 2) };
            Grid.SetRow(name, n); Grid.SetRow(wert, n); Grid.SetColumn(wert, 1);
            Infos.Children.Add(name);
            Infos.Children.Add(wert);
        }
    }

    // MARK: Liste

    private void TabelleSortieren(object? sender, DataGridColumnEventArgs e)
    {
        e.Handled = true;
        if (e.Column.SortMemberPath is { Length: > 0 } spalte) _m.Sortieren(spalte);
    }

    private async void TabelleDoppelklick(object? sender, TappedEventArgs e)
    {
        if (e.Source is Control { DataContext: FilmZeile z }) await LadenAsync([z]);
    }

    private async void AuswahlLaden(object? sender, RoutedEventArgs e)
    {
        var gewaehlt = Tabelle.SelectedItems.OfType<FilmZeile>().ToList();
        if (gewaehlt.Count == 0 && _m.Auswahl is { } a) gewaehlt.Add(a);
        if (gewaehlt.Count > 0) await LadenAsync(gewaehlt);
    }

    /// <summary>Legt Filme in die Warteschlange und warnt vor doppelten Downloads.</summary>
    private async Task LadenAsync(List<FilmZeile> zeilen)
    {
        var laufend = new List<FilmZeile>();
        var fertig = new List<FilmZeile>();
        foreach (var z in zeilen)
        {
            if (_m.Downloads.IstInWarteschlange(z.Film.Id)) laufend.Add(z);
            else if (_m.Downloads.IstFertig(z.Film.Id)) fertig.Add(z);
            else _m.Downloads.Hinzufuegen(new DownloadAuftrag(z));
        }
        _m.DownloadHinweisAktualisieren();

        if (laufend.Count > 0)
        {
            await HinweisFenster.ZeigenAsync(this, "Wird bereits heruntergeladen",
                laufend.Count == 1 ? $"„{laufend[0].AnzeigeTitel}“ ist schon in der Warteschlange."
                                   : $"{laufend.Count} der Filme sind schon in der Warteschlange.");
        }
        else if (fertig.Count > 0)
        {
            var nochmal = await HinweisFenster.ZeigenAsync(this, "Schon heruntergeladen",
                fertig.Count == 1 ? $"„{fertig[0].AnzeigeTitel}“ wurde bereits geladen. Erneut laden?"
                                  : $"{fertig.Count} der Filme wurden bereits geladen. Erneut laden?",
                "Erneut laden", "Abbrechen");
            if (nochmal)
                foreach (var z in fertig) _m.Downloads.Hinzufuegen(new DownloadAuftrag(z, ueberschreiben: true));
        }
    }

    private void ImdbOeffnen(object? sender, RoutedEventArgs e)
    {
        if (_m.Auswahl?.Imdb is { } i) Sendungsseite.Oeffnen(i.Url);
    }

    private void SendungsseiteOeffnen(object? sender, RoutedEventArgs e) => _m.SendungsseiteOeffnen();

    // MARK: Kopfzeile

    private async void Aktualisieren(object? sender, RoutedEventArgs e) => await _m.ListeLadenAsync(true);

    private void FilterTeilEntfernen(object? sender, RoutedEventArgs e)
    {
        if (sender is Button { Tag: string id }) _m.FilterTeilEntfernen(id);
    }

    private async void FilterOeffnen(object? sender, RoutedEventArgs e)
    {
        var fenster = new FilterFenster(_m.Filter.Kopie(), _m.SenderListe, _m.ImdbIndex?.Genres.ToList() ?? new List<string>(),
                                        _m.GespeicherterFilter, _m.ImdbIndex is null);
        await fenster.ShowDialog(this);
        switch (fenster.Ergebnis)
        {
            case FilterFenster.Aktion.Uebernehmen:
                _m.Filter = fenster.Filter;
                break;
            case FilterFenster.Aktion.Aktualisieren when _m.GespeicherterFilter is { } g:
                g.Filter = fenster.Filter.Kopie();
                Einstellungen.Aktuell.Speichern();
                _m.Filter = fenster.Filter;
                break;
            case FilterFenster.Aktion.NeuSpeichern:
                var neu = fenster.Filter.Kopie();
                // Der neue Filter merkt sich auch den gerade gewählten Bereich
                if (neu.Art == InhaltsArt.Alles)
                {
                    if (_m.Bereich.Art == BereichArt.Spielfilme) neu.Art = InhaltsArt.Spielfilme;
                    if (_m.Bereich.Art == BereichArt.Serien) neu.Art = InhaltsArt.Serien;
                }
                if (_m.Bereich is { Art: BereichArt.Sender, Sender: { } s } && neu.Sender.Count == 0) neu.Sender = [s];
                var eintrag = new GespeicherterFilter { Name = fenster.FilterName, Filter = neu };
                Einstellungen.Aktuell.Filter.Add(eintrag);
                Einstellungen.Aktuell.Speichern();
                _m.SeitenleisteAufbauen();
                _m.AuswahlSeite = _m.Seitenleiste.FirstOrDefault(x => x.Bereich?.FilterId == eintrag.Id);
                break;
            case FilterFenster.Aktion.Loeschen when _m.GespeicherterFilter is { } g:
                Einstellungen.Aktuell.Filter.Remove(g);
                Einstellungen.Aktuell.Speichern();
                _m.SeitenleisteAufbauen();
                _m.AuswahlSeite = _m.Seitenleiste.FirstOrDefault(x => x.Bereich?.Art == BereichArt.Spielfilme);
                break;
        }
    }

    private async void EinstellungenOeffnen(object? sender, RoutedEventArgs e)
    {
        var vorher = (Einstellungen.Aktuell.ImdbAktiv, Einstellungen.Aktuell.LaufzeitToleranz);
        var fenster = new EinstellungenFenster(_m);
        await fenster.ShowDialog(this);
        Einstellungen.Aktuell.Speichern();
        _m.Melden_Einstellungen();
        if (fenster.ImdbNeuLaden || vorher != (Einstellungen.Aktuell.ImdbAktiv, Einstellungen.Aktuell.LaufzeitToleranz))
            await _m.ImdbVorbereitenAsync(fenster.ImdbNeuLaden);
    }

    // MARK: Seitenleiste

    private void SenderUmschalten(object? sender, RoutedEventArgs e)
    {
        if (sender is MenuItem { DataContext: SeitenEintrag { Bereich: { Art: BereichArt.Sender, Sender: { } name } } eintrag })
            _m.SenderUmschalten(name, sichtbar: eintrag.IstAusgeblendet);
    }

    // MARK: Downloads

    private void ErledigteEntfernen(object? sender, RoutedEventArgs e) => _m.Downloads.ErledigteEntfernen();

    private void DownloadAbbrechen(object? sender, RoutedEventArgs e)
    {
        if (sender is Control { DataContext: DownloadAuftrag a }) _m.Downloads.Abbrechen(a);
    }

    private void DownloadErneut(object? sender, RoutedEventArgs e)
    {
        if (sender is Control { DataContext: DownloadAuftrag a }) _m.Downloads.Erneut(a);
    }

    private void DownloadZeigen(object? sender, RoutedEventArgs e)
    {
        if (sender is Control { DataContext: DownloadAuftrag a }) DownloadDienst.ImExplorerZeigen(a);
    }
}
