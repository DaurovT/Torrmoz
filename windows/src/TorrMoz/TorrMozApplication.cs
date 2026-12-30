using Avalonia;
using Avalonia.Controls;
using Avalonia.Controls.ApplicationLifetimes;
using Avalonia.Platform;
using Avalonia.Styling;
using Avalonia.Threading;
using TorrMoz.App.System;
using TorrMoz.App.Ui;
using TorrMoz.Core;

namespace TorrMoz.App;

public sealed class TorrMozApplication : Application
{
    public static SingleInstance? Instance { get; set; }

    private IClassicDesktopStyleApplicationLifetime _desktop = null!;
    private AppModel? _model;
    private MainWindow? _window;
    private Tray? _tray;
    private SettingsWindow? _settingsWindow;
    private AddWindow? _addWindow;
    private DispatcherTimer? _timer, _updateTimer;
    private readonly Updater _updater = new();
    private bool _quitting;

    public override void Initialize()
    {
        Name = "TorrMoz";
        RequestedThemeVariant = ThemeVariant.Default;
        Palette.AddStyles(this);
    }

    public override void OnFrameworkInitializationCompleted()
    {
        if (ApplicationLifetime is not IClassicDesktopStyleApplicationLifetime desktop) return;
        _desktop = desktop;
        _desktop.ShutdownMode = ShutdownMode.OnExplicitShutdown;
        try
        {
            Start();
        }
        catch (Exception e)
        {
            Palette.Apply(this, Accent.Indigo);
            var error = new MessageWindow(L.T("Не удалось запустить TorrMoz"), e.Message);
            error.Closed += (_, _) => _desktop.Shutdown();
            error.Show();
        }
        base.OnFrameworkInitializationCompleted();
    }

    private void Start()
    {
        // TORRMOZ_DATA keeps development runs away from real data. The Mac app owns "TorrMoz" on macOS.
        var data = Environment.GetEnvironmentVariable("TORRMOZ_DATA") ?? Path.Combine(
            Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData),
            OperatingSystem.IsWindows() ? "TorrMoz" : "TorrMoz-windows-dev");
        var settings = Settings.Load(Path.Combine(data, "app.json"));
        Palette.Apply(this, settings.Accent);

        var engine = new TransmissionEngine(Path.Combine(data, "engine"), settings.DownloadFolder);
        _model = new AppModel(engine, settings, new DesktopPlatform(), action => Dispatcher.UIThread.Post(action));
        _window = new MainWindow(_model, ShowSettings) { Icon = AppIcon() };
        _window.Closing += (_, e) =>
        {
            if (_quitting || e.CloseReason is WindowCloseReason.OSShutdown or WindowCloseReason.ApplicationShutdown) return;
            e.Cancel = true;
            if (_model.Settings.ShowTrayIcon) _window.Hide();
            else Quit();
        };
        _tray = new Tray(_model, ShowWindow, () => { ShowWindow(); _window.ChooseFiles(); }, Quit);

        _model.WindowRequested += ShowWindow;
        _model.AddRequested += _ => Dispatcher.UIThread.Post(ShowNextAdd);
        _model.Alert += message => Show(new MessageWindow(message));
        _model.ConfirmDelete += request => Show(new MessageWindow(request.Title, request.Message, L.T("Удалить"),
            () => _model.Remove(request.Ids, withFiles: true)));

        _timer = new DispatcherTimer(TimeSpan.FromSeconds(1), DispatcherPriority.Background, (_, _) => _model.Refresh());
        _timer.Start();
        _updateTimer = new DispatcherTimer(TimeSpan.FromHours(12), DispatcherPriority.Background, (_, _) => CheckForUpdates());
        _updateTimer.Start();
        CheckForUpdates();

        _desktop.ShutdownRequested += (_, _) => Stop();
        _desktop.Exit += (_, _) => Stop();

        if (OperatingSystem.IsWindows() && _updater.IsInstalled) Associations.Register();
        Instance?.Listen(args => Dispatcher.UIThread.Post(() =>
        {
            ShowWindow();
            Open(args);
        }));

        _model.Refresh();
        ShowWindow();
        Open(_desktop.Args ?? []);
    }

    /// <summary>Arguments from Explorer, a browser or a clicked notification.</summary>
    private void Open(string[] args)
    {
        foreach (var arg in args)
        {
            if (arg.StartsWith("torrmoz:reveal?", StringComparison.OrdinalIgnoreCase))
            {
                // Web pages can open this scheme too: only ever show a torrent we have.
                var path = Uri.UnescapeDataString(arg[(arg.IndexOf('?') + 1)..]);
                if (_model!.Items.Any(i => Settings.PathComparer.Equals(i.ContentPath, path))) DesktopPlatform.Reveal(path);
            }
        }
        _model!.Open(args);
    }

    private static WindowIcon AppIcon() => new(AssetLoader.Open(new Uri("avares://TorrMoz/Assets/TorrMoz.ico")));

    private void ShowWindow()
    {
        if (_window is null) return;
        _window.Show();
        if (_window.WindowState == WindowState.Minimized) _window.WindowState = WindowState.Normal;
        _window.Activate();
    }

    private void Show(Window dialog)
    {
        ShowWindow();
        dialog.Icon = AppIcon();
        _ = dialog.ShowDialog(_window!);
    }

    private void ShowNextAdd()
    {
        if (_addWindow is not null || _model!.AddQueue.Count == 0) return;
        _addWindow = new AddWindow(_model, _model.AddQueue[0]);
        _addWindow.Closed += (_, _) =>
        {
            _addWindow = null;
            if (!_quitting) Dispatcher.UIThread.Post(ShowNextAdd);
        };
        Show(_addWindow);
    }

    private void ShowSettings()
    {
        if (_settingsWindow is not null)
        {
            _settingsWindow.Activate();
            return;
        }
        _settingsWindow = new SettingsWindow(_model!, _updater, () => Palette.Apply(this, _model!.Settings.Accent), () =>
        {
            Stop();
            _updater.RestartAndApply();
        });
        _settingsWindow.Closed += (_, _) => _settingsWindow = null;
        Show(_settingsWindow);
    }

    private async void CheckForUpdates()
    {
        if (_model!.Settings.AutomaticUpdates && _updater.IsInstalled && !_updater.IsReady) await _updater.CheckAsync();
    }

    private void Quit()
    {
        Stop();
        _updater.ApplyOnExit();
        _desktop.Shutdown();
    }

    /// <summary>Saves resume data. Takes at most 5 seconds.</summary>
    private void Stop()
    {
        if (_quitting) return;
        _quitting = true;
        _timer?.Stop();
        _updateTimer?.Stop();
        _tray?.Dispose();
        _window?.Hide();
        _model?.Dispose();
    }
}
