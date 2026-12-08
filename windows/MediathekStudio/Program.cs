using Avalonia;

namespace MediathekStudio;

internal static class Program
{
    [STAThread]
    public static int Main(string[] args)
    {
        // Automatischer Test beim Bauen auf GitHub
        if (args.Length >= 2 && args[0] == "--selbsttest") return Selbsttest.Ausfuehren(args[1]);
        return BuildAvaloniaApp().StartWithClassicDesktopLifetime(args);
    }

    public static AppBuilder BuildAvaloniaApp() =>
        AppBuilder.Configure<App>().UsePlatformDetect().LogToTrace();
}
