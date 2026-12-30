using Avalonia;
using TorrMoz.App.System;
using Velopack;

namespace TorrMoz.App;

internal static class Program
{
    [STAThread]
    public static void Main(string[] args)
    {
        // Handles install, update and uninstall hooks; must run before anything else.
        var velopack = VelopackApp.Build();
        if (OperatingSystem.IsWindows())
        {
            velopack = velopack
                .OnAfterInstallFastCallback(_ => { if (OperatingSystem.IsWindows()) Associations.Register(); })
                .OnAfterUpdateFastCallback(_ => { if (OperatingSystem.IsWindows()) Associations.Register(); })
                .OnBeforeUninstallFastCallback(_ => { if (OperatingSystem.IsWindows()) Associations.Unregister(); });
        }
        velopack.Run();

        using var instance = SingleInstance.Acquire();
        if (instance is null)
        {
            SingleInstance.Send(args);
            return;
        }
        TorrMozApplication.Instance = instance;
        BuildAvaloniaApp().StartWithClassicDesktopLifetime(args);
    }

    public static AppBuilder BuildAvaloniaApp() =>
        AppBuilder.Configure<TorrMozApplication>().UsePlatformDetect().LogToTrace();
}
