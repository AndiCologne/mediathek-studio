using System.ComponentModel;
using Avalonia;
using Avalonia.Controls;
using Avalonia.Controls.Primitives;
using Avalonia.Layout;
using Avalonia.Media;
using Avalonia.Platform.Storage;
using MediathekStudio.Models;
using MediathekStudio.Services;

namespace MediathekStudio.Views;

/// <summary>Kleine Bausteine für die Dialoge.</summary>
internal static class Bau
{
    public static TextBlock Text(string t, double groesse = 14, FontWeight gewicht = FontWeight.Normal, double deckkraft = 1) =>
        new() { Text = t, FontSize = groesse, FontWeight = gewicht, Opacity = deckkraft, TextWrapping = TextWrapping.Wrap };

    public static TextBlock Ueberschrift(string t) =>
        new() { Text = t, FontSize = 13, FontWeight = FontWeight.SemiBold, Opacity = 0.7, Margin = new Thickness(0, 14, 0, 4) };

    public static Border Karte(Control inhalt) => new()
    {
        Child = inhalt,
        Padding = new Thickness(14, 10),
        CornerRadius = new CornerRadius(8),
        Background = new SolidColorBrush(Color.FromArgb(0x14, 0x80, 0x80, 0x80))
    };

    public static Button Knopf(string text, Action klick, bool betont = false)
    {
        var b = new Button { Content = text, MinWidth = 90, HorizontalContentAlignment = HorizontalAlignment.Center };
        if (betont) b.Classes.Add("accent");
        b.Click += (_, _) => klick();
        return b;
    }

    /// <summary>Kästchen zum An- und Abwählen (Sender, Genres).</summary>
    public static ToggleButton Chip(string text, bool aktiv, Action<bool> geaendert)
    {
        var t = new ToggleButton
        {
            Content = text, IsChecked = aktiv, Padding = new Thickness(10, 3), Margin = new Thickness(0, 0, 6, 6),
            CornerRadius = new CornerRadius(12), FontSize = 13
        };
        t.IsCheckedChanged += (_, _) => geaendert(t.IsChecked == true);
        return t;
    }
}

// MARK: - Hinweis

public sealed class HinweisFenster : Window
{
    private bool _ok;

    private HinweisFenster(string titel, string text, string ok, string? abbrechen)
    {
        Title = titel;
        Width = 420;
        SizeToContent = SizeToContent.Height;
        CanResize = false;
        WindowStartupLocation = WindowStartupLocation.CenterOwner;
        var knoepfe = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 8, HorizontalAlignment = HorizontalAlignment.Right };
        if (abbrechen is not null) knoepfe.Children.Add(Bau.Knopf(abbrechen, Close));
        knoepfe.Children.Add(Bau.Knopf(ok, () => { _ok = true; Close(); }, betont: true));
        Content = new StackPanel
        {
            Margin = new Thickness(24), Spacing = 12,
            Children = { Bau.Text(titel, 17, FontWeight.SemiBold), Bau.Text(text), knoepfe }
        };
    }

    public static async Task<bool> ZeigenAsync(Window besitzer, string titel, string text, string ok = "OK", string? abbrechen = null)
    {
        var f = new HinweisFenster(titel, text, ok, abbrechen);
        await f.ShowDialog(besitzer);
        return f._ok;
    }
}

// MARK: - Filter

public sealed class FilterFenster : Window
{
    public enum Aktion { Keine, Uebernehmen, Aktualisieren, NeuSpeichern, Loeschen }

    public FilmFilter Filter { get; }
    public Aktion Ergebnis { get; private set; } = Aktion.Keine;
    public string FilterName { get; private set; } = "";

    private readonly List<string> _sender;
    private readonly StackPanel _senderBereich = new();
    private readonly StackPanel _genreBereich = new();

    public FilterFenster(FilmFilter filter, List<string> sender, List<string> genres, GespeicherterFilter? gespeichert, bool imdbFehlt)
    {
        Filter = filter;
        _sender = sender;
        Title = "Filter";
        Width = 640;
        Height = 720;
        WindowStartupLocation = WindowStartupLocation.CenterOwner;

        var inhalt = new StackPanel { Margin = new Thickness(24, 12, 24, 24) };

        // Inhalt
        inhalt.Children.Add(Bau.Ueberschrift("Zeigen"));
        inhalt.Children.Add(Auswahl(new[] { "Alles", "Spielfilme", "Serien" }, (int)Filter.Art, i => Filter.Art = (InhaltsArt)i));

        // Sender
        inhalt.Children.Add(Bau.Ueberschrift("Sender"));
        var senderKnoepfe = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 8, Margin = new Thickness(0, 0, 0, 6) };
        senderKnoepfe.Children.Add(Bau.Knopf("Alle", () => { Filter.Sender = []; SenderAufbauen(); }));
        senderKnoepfe.Children.Add(Bau.Knopf("Nur ARD & ZDF", () =>
        {
            Filter.Sender = _sender.Where(s => SenderGruppen.Gruppe(s) is SenderGruppe.ARD or SenderGruppe.ZDF or SenderGruppe.DrittePrograme).ToHashSet();
            SenderAufbauen();
        }));
        inhalt.Children.Add(senderKnoepfe);
        inhalt.Children.Add(_senderBereich);
        SenderAufbauen();

        // Fassung und Länge
        inhalt.Children.Add(Bau.Ueberschrift("Sprache"));
        inhalt.Children.Add(Auswahl(new[] { "Deutsch", "Alle", "Originalfassung" }, (int)Filter.Sprache, i => Filter.Sprache = (SprachFilter)i));

        inhalt.Children.Add(Bau.Ueberschrift("Länge in Minuten"));
        var laenge = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 10 };
        laenge.Children.Add(Bau.Text("mindestens"));
        laenge.Children.Add(Zahl(Filter.MindestMinuten, 0, 300, 10, v => Filter.MindestMinuten = v));
        laenge.Children.Add(Bau.Text("höchstens"));
        laenge.Children.Add(Zahl(Filter.HoechstMinuten, 0, 300, 10, v => Filter.HoechstMinuten = v));
        laenge.Children.Add(Bau.Text("(0 = egal)", 12, deckkraft: 0.6));
        foreach (var c in laenge.Children.OfType<TextBlock>()) c.VerticalAlignment = VerticalAlignment.Center;
        inhalt.Children.Add(laenge);

        inhalt.Children.Add(Bau.Ueberschrift("Gesendet"));
        var zeitraum = new ComboBox { Width = 220, ItemsSource = new[] { "Beliebig", "Letzte 24 Stunden", "Letzte 7 Tage", "Letzte 30 Tage" } };
        var werte = new[] { Zeitraum.Alle, Zeitraum.Tag, Zeitraum.Woche, Zeitraum.Monat };
        zeitraum.SelectedIndex = Array.IndexOf(werte, Filter.Zeitraum);
        zeitraum.SelectionChanged += (_, _) => { if (zeitraum.SelectedIndex >= 0) Filter.Zeitraum = werte[zeitraum.SelectedIndex]; };
        inhalt.Children.Add(zeitraum);

        var sonder = new CheckBox { Content = "Hörfassungen, Gebärdensprache und Trailer ausblenden", IsChecked = Filter.SonderfassungenAusblenden, Margin = new Thickness(0, 8, 0, 0) };
        sonder.IsCheckedChanged += (_, _) => Filter.SonderfassungenAusblenden = sonder.IsChecked == true;
        inhalt.Children.Add(sonder);

        // IMDb
        inhalt.Children.Add(Bau.Ueberschrift("IMDb"));
        if (imdbFehlt)
            inhalt.Children.Add(Bau.Text("Die Bewertungen werden noch vorbereitet. Die IMDb-Filter greifen, sobald sie fertig sind.", 12, deckkraft: 0.6));
        var wertung = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 10 };
        var wertText = Bau.Text("", 14);
        wertText.VerticalAlignment = VerticalAlignment.Center;
        wertText.Width = 70;
        var schieber = new Slider { Minimum = 0, Maximum = 9, TickFrequency = 0.5, IsSnapToTickEnabled = true, Width = 300, Value = Filter.ImdbMindestWertung };
        void WertZeigen() => wertText.Text = Filter.ImdbMindestWertung == 0 ? "egal" : $"ab {Filter.ImdbMindestWertung:0.0}";
        schieber.PropertyChanged += (_, e) =>
        {
            if (e.Property != RangeBase.ValueProperty) return;
            Filter.ImdbMindestWertung = schieber.Value;
            WertZeigen();
        };
        WertZeigen();
        wertung.Children.Add(Bau.Text("Mindestbewertung"));
        wertung.Children.Add(schieber);
        wertung.Children.Add(wertText);
        foreach (var c in wertung.Children.OfType<TextBlock>()) c.VerticalAlignment = VerticalAlignment.Center;
        inhalt.Children.Add(wertung);

        var stimmenWerte = new[] { 0, 1_000, 5_000, 25_000, 100_000 };
        var stimmen = new ComboBox { Width = 220, ItemsSource = stimmenWerte.Select(s => s == 0 ? "egal" : $"ab {s:N0} Stimmen").ToArray() };
        stimmen.SelectedIndex = Math.Max(0, Array.IndexOf(stimmenWerte, Filter.ImdbMindestStimmen));
        stimmen.SelectionChanged += (_, _) => { if (stimmen.SelectedIndex >= 0) Filter.ImdbMindestStimmen = stimmenWerte[stimmen.SelectedIndex]; };
        var stimmenZeile = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 10, Margin = new Thickness(0, 6, 0, 0) };
        var stimmenText = Bau.Text("Mindestens");
        stimmenText.VerticalAlignment = VerticalAlignment.Center;
        stimmenZeile.Children.Add(stimmenText);
        stimmenZeile.Children.Add(stimmen);
        inhalt.Children.Add(stimmenZeile);

        var nurImdb = new CheckBox { Content = "Nur Sendungen mit IMDb-Eintrag", IsChecked = Filter.NurMitImdb, Margin = new Thickness(0, 6, 0, 0) };
        nurImdb.IsCheckedChanged += (_, _) => Filter.NurMitImdb = nurImdb.IsChecked == true;
        inhalt.Children.Add(nurImdb);

        var ausgeblendet = new HashSet<string> { "Adult", "News", "Talk-Show", "Game-Show", "Reality-TV", "Short" };
        var genreListe = genres.Where(g => !ausgeblendet.Contains(g)).ToList();
        if (genreListe.Count > 0)
        {
            inhalt.Children.Add(Bau.Ueberschrift("Genres (leer = alle)"));
            var wrap = new WrapPanel();
            foreach (var g in genreListe)
            {
                var name = g;
                wrap.Children.Add(Bau.Chip(ImdbGenre.Deutsch(g), Filter.Genres.Contains(g), an =>
                {
                    if (an) Filter.Genres.Add(name); else Filter.Genres.Remove(name);
                }));
            }
            inhalt.Children.Add(wrap);
        }

        // Knöpfe unten
        var links = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 8 };
        links.Children.Add(Bau.Knopf("Zurücksetzen", () => { Ergebnis = Aktion.Uebernehmen; FilterLeeren(); Close(); }));
        if (gespeichert is not null)
            links.Children.Add(Bau.Knopf("Filter löschen", async () =>
            {
                if (await HinweisFenster.ZeigenAsync(this, "Filter löschen", $"„{gespeichert.Name}“ wirklich löschen?", "Löschen", "Abbrechen"))
                { Ergebnis = Aktion.Loeschen; Close(); }
            }));
        var rechts = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 8, HorizontalAlignment = HorizontalAlignment.Right };
        if (gespeichert is not null)
            rechts.Children.Add(Bau.Knopf($"„{gespeichert.Name}“ aktualisieren", () => { Ergebnis = Aktion.Aktualisieren; Close(); }));
        rechts.Children.Add(Bau.Knopf("Als Filter speichern …", async () =>
        {
            var name = await NamensFenster.FragenAsync(this);
            if (string.IsNullOrWhiteSpace(name)) return;
            FilterName = name.Trim();
            Ergebnis = Aktion.NeuSpeichern;
            Close();
        }));
        rechts.Children.Add(Bau.Knopf("Anwenden", () => { Ergebnis = Aktion.Uebernehmen; Close(); }, betont: true));

        var unten = new Grid { ColumnDefinitions = new ColumnDefinitions("Auto,*"), Margin = new Thickness(24, 12) };
        unten.Children.Add(links);
        Grid.SetColumn(rechts, 1);
        unten.Children.Add(rechts);

        var dock = new DockPanel();
        DockPanel.SetDock(unten, Dock.Bottom);
        dock.Children.Add(unten);
        dock.Children.Add(new ScrollViewer { Content = inhalt });
        Content = dock;
    }

    private void FilterLeeren()
    {
        var leer = new FilmFilter();
        Filter.Art = leer.Art; Filter.Sender = []; Filter.Sprache = leer.Sprache;
        Filter.MindestMinuten = 0; Filter.HoechstMinuten = 0; Filter.Zeitraum = leer.Zeitraum;
        Filter.SonderfassungenAusblenden = true; Filter.ImdbMindestWertung = 0; Filter.ImdbMindestStimmen = 0;
        Filter.NurMitImdb = false; Filter.Genres = [];
    }

    /// <summary>Leere Auswahl heißt „alle Sender“. Ein Klick nimmt einen Sender heraus bzw. wieder hinein.</summary>
    private void SenderAufbauen()
    {
        _senderBereich.Children.Clear();
        foreach (var gruppe in Enum.GetValues<SenderGruppe>())
        {
            var liste = _sender.Where(s => SenderGruppen.Gruppe(s) == gruppe).ToList();
            if (liste.Count == 0) continue;
            _senderBereich.Children.Add(Bau.Text(SenderGruppen.Name(gruppe), 12, FontWeight.SemiBold, 0.6));
            var wrap = new WrapPanel { Margin = new Thickness(0, 2, 0, 4) };
            foreach (var s in liste)
            {
                var name = s;
                wrap.Children.Add(Bau.Chip(s, Filter.Sender.Count == 0 || Filter.Sender.Contains(s), an =>
                {
                    var auswahl = Filter.Sender.Count == 0 ? _sender.ToHashSet() : Filter.Sender;
                    if (an) auswahl.Add(name); else auswahl.Remove(name);
                    Filter.Sender = auswahl.Count == _sender.Count || auswahl.Count == 0 ? new HashSet<string>() : auswahl;
                }));
            }
            _senderBereich.Children.Add(wrap);
        }
    }

    private static Control Auswahl(string[] namen, int gewaehlt, Action<int> geaendert)
    {
        var leiste = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 4 };
        var knoepfe = new List<ToggleButton>();
        for (var i = 0; i < namen.Length; i++)
        {
            var index = i;
            var t = new ToggleButton { Content = namen[i], IsChecked = i == gewaehlt, MinWidth = 110, HorizontalContentAlignment = HorizontalAlignment.Center };
            t.Click += (_, _) =>
            {
                foreach (var k in knoepfe) k.IsChecked = k == t;
                geaendert(index);
            };
            knoepfe.Add(t);
            leiste.Children.Add(t);
        }
        return leiste;
    }

    private static NumericUpDown Zahl(int wert, int min, int max, int schritt, Action<int> geaendert)
    {
        var n = new NumericUpDown { Value = wert, Minimum = min, Maximum = max, Increment = schritt, Width = 130, FormatString = "0" };
        n.ValueChanged += (_, e) => geaendert((int)(e.NewValue ?? 0));
        return n;
    }
}

/// <summary>Fragt nach einem Namen für einen gespeicherten Filter.</summary>
public sealed class NamensFenster : Window
{
    private string? _name;

    private NamensFenster()
    {
        Title = "Filter speichern";
        Width = 400;
        SizeToContent = SizeToContent.Height;
        CanResize = false;
        WindowStartupLocation = WindowStartupLocation.CenterOwner;
        var feld = new TextBox { Watermark = "Name, z. B. „Gute Krimis“" };
        var knoepfe = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 8, HorizontalAlignment = HorizontalAlignment.Right };
        knoepfe.Children.Add(Bau.Knopf("Abbrechen", Close));
        knoepfe.Children.Add(Bau.Knopf("Speichern", () => { _name = feld.Text; Close(); }, betont: true));
        Content = new StackPanel
        {
            Margin = new Thickness(24), Spacing = 12,
            Children =
            {
                Bau.Text("Filter speichern", 17, FontWeight.SemiBold),
                Bau.Text("Der Filter erscheint danach in der Seitenleiste unter „Meine Filter“.", 13, deckkraft: 0.7),
                feld, knoepfe
            }
        };
        Opened += (_, _) => feld.Focus();
    }

    public static async Task<string?> FragenAsync(Window besitzer)
    {
        var f = new NamensFenster();
        await f.ShowDialog(besitzer);
        return f._name;
    }
}

// MARK: - Einstellungen

public sealed class EinstellungenFenster : Window
{
    public bool ImdbNeuLaden { get; private set; }

    public EinstellungenFenster(HauptModell m)
    {
        var e = Einstellungen.Aktuell;
        Title = "Einstellungen";
        Width = 620;
        Height = 660;
        WindowStartupLocation = WindowStartupLocation.CenterOwner;

        var inhalt = new StackPanel { Margin = new Thickness(24, 12, 24, 24) };

        // Speicherort
        inhalt.Children.Add(Bau.Ueberschrift("Speicherort für Filme"));
        var ziel = Bau.Text(e.Zielordner);
        ziel.VerticalAlignment = VerticalAlignment.Center;
        var zielZeile = new DockPanel();
        var waehlen = Bau.Knopf("Ändern …", async () =>
        {
            if (await OrdnerWaehlenAsync(this, e.Zielordner) is { } pfad) { e.Zielordner = pfad; ziel.Text = pfad; }
        });
        DockPanel.SetDock(waehlen, Dock.Right);
        zielZeile.Children.Add(waehlen);
        zielZeile.Children.Add(ziel);
        inhalt.Children.Add(Bau.Karte(zielZeile));
        inhalt.Children.Add(Bau.Text("Eine externe Festplatte, ein USB-Stick oder ein Netzlaufwerk (NAS) geht auch.", 12, deckkraft: 0.6));

        inhalt.Children.Add(Haken("Jeden Film in einen eigenen Ordner „Titel (Jahr)“", e.OrdnerJeFilm, v => e.OrdnerJeFilm = v));
        inhalt.Children.Add(Haken("Infos (NFO), Poster und Hintergrundbild mitspeichern", e.MetadatenSchreiben, v => e.MetadatenSchreiben = v));
        inhalt.Children.Add(Haken("Vorschaubild der Sendungsseite verwenden", e.Vorschaubilder, v => e.Vorschaubilder = v));

        // Export
        inhalt.Children.Add(Bau.Ueberschrift("Umwandlung"));
        var presets = Enum.GetValues<ExportPreset>();
        var preset = new ComboBox { Width = 280, ItemsSource = presets.Select(ExportPresets.Name).ToArray(), SelectedIndex = Array.IndexOf(presets, e.Preset) };
        var beschreibung = Bau.Text(ExportPresets.Beschreibung(e.Preset), 12, deckkraft: 0.6);
        preset.SelectionChanged += (_, _) =>
        {
            if (preset.SelectedIndex < 0) return;
            e.Preset = presets[preset.SelectedIndex];
            beschreibung.Text = ExportPresets.Beschreibung(e.Preset);
        };
        inhalt.Children.Add(preset);
        inhalt.Children.Add(beschreibung);
        var encoder = Bau.Text("Wird geprüft, welche Grafikkarte die Umwandlung beschleunigen kann …", 12, deckkraft: 0.6);
        inhalt.Children.Add(encoder);
        Opened += async (_, _) =>
        {
            if (FFmpeg.Pfad("ffmpeg") is null) { encoder.Text = "ffmpeg fehlt. Bitte Mediathek Studio neu installieren."; return; }
            var name = await FFmpeg.EncoderAsync("hevc");
            encoder.Text = "Umwandlung mit: " + FFmpeg.EncoderName(name);
        };

        // IMDb
        inhalt.Children.Add(Bau.Ueberschrift("Bewertungen (IMDb)"));
        inhalt.Children.Add(Haken("IMDb-Bewertungen und Genres verwenden", e.ImdbAktiv, v => e.ImdbAktiv = v));
        var stand = Bau.Text(m.ImdbText, 12, deckkraft: 0.6);
        inhalt.Children.Add(stand);
        var neu = Bau.Knopf("Bewertungen jetzt aktualisieren", () => { ImdbNeuLaden = true; Close(); });
        neu.Margin = new Thickness(0, 6, 0, 0);
        inhalt.Children.Add(neu);
        inhalt.Children.Add(Bau.Text("Nutzt die freien IMDb-Daten (nur für nicht-kommerzielle Zwecke). Sie werden einmal pro Woche erneuert.", 12, deckkraft: 0.6));

        // Sender
        inhalt.Children.Add(Bau.Ueberschrift("Sender in der Seitenleiste"));
        inhalt.Children.Add(Bau.Text("Ausgeblendete Sender stehen links unten unter „Ausgeblendet“ und erscheinen nicht in Spielfilme, Serien und Alle Sendungen. Tipp: Rechtsklick auf einen Sender in der Seitenleiste geht auch.", 12, deckkraft: 0.6));
        foreach (var gruppe in Enum.GetValues<SenderGruppe>())
        {
            var liste = m.SenderListe.Where(s => SenderGruppen.Gruppe(s) == gruppe).ToList();
            if (liste.Count == 0) continue;
            inhalt.Children.Add(Bau.Text(SenderGruppen.Name(gruppe), 12, FontWeight.SemiBold, 0.6));
            var wrap = new WrapPanel { Margin = new Thickness(0, 2, 0, 6) };
            foreach (var s in liste)
            {
                var name = s;
                var haken = new CheckBox { Content = s, IsChecked = !e.AusgeblendeteSender.Contains(s), MinWidth = 140 };
                haken.IsCheckedChanged += (_, _) =>
                {
                    if (haken.IsChecked == true) e.AusgeblendeteSender.Remove(name); else e.AusgeblendeteSender.Add(name);
                };
                wrap.Children.Add(haken);
            }
            inhalt.Children.Add(wrap);
        }

        // Optionale Schlüssel
        inhalt.Children.Add(Bau.Ueberschrift("Kinoposter und weitere Bewertungen (optional)"));
        inhalt.Children.Add(Bau.Text(Einstellungen.EingebauterTmdbSchluessel.Length > 0
            ? "Kinoposter kommen von TMDB, ein Schlüssel ist bereits eingebaut. Diese App nutzt die TMDB-API, ist aber nicht von TMDB unterstützt oder zertifiziert."
            : "Für Kinoposter einen kostenlosen TMDB-Schlüssel eintragen (themoviedb.org).", 12, deckkraft: 0.6));
        inhalt.Children.Add(Feld("Eigener TMDB-Schlüssel", e.EigenerTmdbSchluessel, v => e.EigenerTmdbSchluessel = v));
        inhalt.Children.Add(Feld("OMDb-Schlüssel (Rotten Tomatoes, Metacritic)", e.OmdbSchluessel, v => e.OmdbSchluessel = v));

        // Deinstallieren
        var deinstaller = Path.Combine(AppContext.BaseDirectory, "unins000.exe");
        if (File.Exists(deinstaller))
        {
            inhalt.Children.Add(Bau.Ueberschrift("Mediathek Studio entfernen"));
            inhalt.Children.Add(Bau.Text("Entfernt die App von diesem PC. Deine geladenen Filme bleiben erhalten.", 12, deckkraft: 0.6));
            var entfernen = Bau.Knopf("Deinstallieren …", async () =>
            {
                if (!await HinweisFenster.ZeigenAsync(this, "Mediathek Studio deinstallieren",
                        "Die App wird beendet und das Deinstallationsprogramm gestartet. Deine geladenen Filme bleiben erhalten.",
                        "Deinstallieren", "Abbrechen")) return;
                try
                {
                    System.Diagnostics.Process.Start(new System.Diagnostics.ProcessStartInfo(deinstaller) { UseShellExecute = true });
                    Environment.Exit(0);
                }
                catch (Exception ex)
                {
                    await HinweisFenster.ZeigenAsync(this, "Deinstallieren nicht möglich", ex.Message);
                }
            });
            entfernen.Margin = new Thickness(0, 6, 0, 0);
            inhalt.Children.Add(entfernen);
        }

        var unten = new StackPanel { Orientation = Orientation.Horizontal, HorizontalAlignment = HorizontalAlignment.Right, Margin = new Thickness(24, 12) };
        unten.Children.Add(Bau.Knopf("Fertig", Close, betont: true));
        var dock = new DockPanel();
        DockPanel.SetDock(unten, Dock.Bottom);
        dock.Children.Add(unten);
        dock.Children.Add(new ScrollViewer { Content = inhalt });
        Content = dock;
    }

    private static CheckBox Haken(string text, bool wert, Action<bool> geaendert)
    {
        var c = new CheckBox { Content = text, IsChecked = wert, Margin = new Thickness(0, 6, 0, 0) };
        c.IsCheckedChanged += (_, _) => geaendert(c.IsChecked == true);
        return c;
    }

    private static Control Feld(string titel, string wert, Action<string> geaendert)
    {
        var t = new TextBox { Text = wert, PasswordChar = '•', Watermark = titel, Margin = new Thickness(0, 6, 0, 0) };
        t.TextChanged += (_, _) => geaendert(t.Text ?? "");
        return t;
    }

    public static async Task<string?> OrdnerWaehlenAsync(Window besitzer, string start)
    {
        var sp = besitzer.StorageProvider;
        IStorageFolder? startOrdner = null;
        try { if (Directory.Exists(start)) startOrdner = await sp.TryGetFolderFromPathAsync(start); } catch { /* egal */ }
        var ergebnis = await sp.OpenFolderPickerAsync(new FolderPickerOpenOptions
        {
            Title = "Speicherort für Filme wählen",
            AllowMultiple = false,
            SuggestedStartLocation = startOrdner
        });
        return ergebnis.FirstOrDefault()?.TryGetLocalPath();
    }
}

// MARK: - Willkommen

/// <summary>Erscheint beim ersten Start: Ladefortschritt und Speicherort.</summary>
public sealed class WillkommenFenster : Window
{
    private readonly HauptModell _m;
    private readonly TextBlock _listeText = Bau.Text("", 12, deckkraft: 0.7);
    private readonly TextBlock _imdbText = Bau.Text("", 12, deckkraft: 0.7);
    private readonly ProgressBar _imdbBalken = new() { Width = 120, Maximum = 100 };
    private readonly TextBlock _zielText = Bau.Text(Einstellungen.Aktuell.Zielordner, 12, deckkraft: 0.7);

    public WillkommenFenster(HauptModell m)
    {
        _m = m;
        Title = "Willkommen";
        Width = 560;
        SizeToContent = SizeToContent.Height;
        CanResize = false;
        WindowStartupLocation = WindowStartupLocation.CenterOwner;

        var symbol = new Image { Width = 88, Height = 88, HorizontalAlignment = HorizontalAlignment.Center };
        try { symbol.Source = new Avalonia.Media.Imaging.Bitmap(Avalonia.Platform.AssetLoader.Open(new Uri("avares://MediathekStudio/Assets/icon-256.png"))); }
        catch { /* ohne Symbol */ }

        var titel = Bau.Text("Willkommen bei Mediathek Studio", 22, FontWeight.SemiBold);
        titel.HorizontalAlignment = HorizontalAlignment.Center;
        var unter = Bau.Text("Filme und Serien aus ARD, ZDF, arte und 3sat finden, laden und platzsparend ablegen.", 13, deckkraft: 0.7);
        unter.TextAlignment = TextAlignment.Center;

        var aendern = Bau.Knopf("Ändern …", async () =>
        {
            if (await EinstellungenFenster.OrdnerWaehlenAsync(this, Einstellungen.Aktuell.Zielordner) is { } p)
            {
                Einstellungen.Aktuell.Zielordner = p;
                Einstellungen.Aktuell.Speichern();
                _zielText.Text = p;
            }
        });

        var schritte = new StackPanel { Spacing = 12 };
        schritte.Children.Add(Schritt("1", "Filmliste", _listeText, null));
        schritte.Children.Add(Schritt("2", "Bewertungen und Genres (IMDb)", _imdbText, _imdbBalken));
        schritte.Children.Add(Schritt("3", "Speicherort für Filme", _zielText, aendern));

        var hinweis = Bau.Text("Du kannst sofort loslegen. Die Bewertungen erscheinen automatisch, sobald sie geladen sind. " +
                               "Das passiert nur beim ersten Start und dauert ein paar Minuten.", 13, deckkraft: 0.7);
        hinweis.TextAlignment = TextAlignment.Center;

        var los = Bau.Knopf("Los geht’s", Close, betont: true);
        los.HorizontalAlignment = HorizontalAlignment.Center;
        los.MinWidth = 160;
        los.Padding = new Thickness(16, 8);

        Content = new StackPanel
        {
            Margin = new Thickness(32), Spacing = 18,
            Children = { symbol, titel, unter, Bau.Karte(schritte), hinweis, los }
        };

        Aktualisieren();
        m.PropertyChanged += Geaendert;
        Closed += (_, _) => m.PropertyChanged -= Geaendert;
    }

    private void Geaendert(object? s, PropertyChangedEventArgs e) => Aktualisieren();

    private void Aktualisieren()
    {
        _listeText.Text = _m.ListeLaedt ? _m.Status
            : _m.ListeFehler ?? (_m.AnzahlFilme > 0 ? $"{_m.AnzahlFilme:N0} Sendungen geladen" : "Wartet …");
        _imdbText.Text = _m.ImdbLaedt ? _m.ImdbText + (_m.ImdbHatFortschritt ? $" {_m.ImdbProzent:0} %" : "")
            : _m.ImdbIndex is not null ? "Bereit" : _m.ImdbText.Length > 0 ? _m.ImdbText : "Wartet … (einmalig etwa 700 MB)";
        _imdbBalken.IsVisible = _m.ImdbLaedt;
        _imdbBalken.IsIndeterminate = !_m.ImdbHatFortschritt;
        _imdbBalken.Value = _m.ImdbProzent;
    }

    private static Control Schritt(string nummer, string titel, TextBlock text, Control? rechts)
    {
        var kreis = new Border
        {
            Width = 24, Height = 24, CornerRadius = new CornerRadius(12),
            Background = new SolidColorBrush(Color.FromArgb(0x40, 0x80, 0x80, 0x80)),
            Child = new TextBlock { Text = nummer, FontWeight = FontWeight.Bold, FontSize = 12, HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center },
            VerticalAlignment = VerticalAlignment.Center, Margin = new Thickness(0, 0, 12, 0)
        };
        var mitte = new StackPanel { Children = { Bau.Text(titel, 14, FontWeight.SemiBold), text } };
        var g = new Grid { ColumnDefinitions = new ColumnDefinitions("Auto,*,Auto") };
        g.Children.Add(kreis);
        Grid.SetColumn(mitte, 1);
        g.Children.Add(mitte);
        if (rechts is not null)
        {
            rechts.VerticalAlignment = VerticalAlignment.Center;
            rechts.Margin = new Thickness(12, 0, 0, 0);
            Grid.SetColumn(rechts, 2);
            g.Children.Add(rechts);
        }
        return g;
    }
}
