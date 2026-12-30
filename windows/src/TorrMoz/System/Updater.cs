using TorrMoz.Core;
using Velopack;
using Velopack.Sources;

namespace TorrMoz.App.System;

/// <summary>
/// Updates from a fixed GitHub release tagged "windows", so Windows builds never become
/// the repository's "latest" release, which the Mac app reads its updates from.
/// </summary>
public sealed class Updater
{
    private const string Feed = "https://github.com/DaurovT/Torrmoz/releases/download/windows";
    private readonly UpdateManager _manager = new(new SimpleWebSource(Feed));
    private UpdateInfo? _ready;

    public bool IsInstalled => _manager.IsInstalled;
    public bool IsReady => _ready is not null;
    public string Version => typeof(Updater).Assembly.GetName().Version?.ToString(3) ?? "";

    /// <summary>Checks and downloads; returns what to tell the user.</summary>
    public async Task<string> CheckAsync()
    {
        if (!IsInstalled) return L.T("Обновления работают в установленной версии TorrMoz");
        try
        {
            var update = await _manager.CheckForUpdatesAsync();
            if (update is null) return L.T("У вас последняя версия");
            await _manager.DownloadUpdatesAsync(update);
            _ready = update;
            return L.T("Версия {0}", update.TargetFullRelease.Version.ToString());
        }
        catch (Exception)
        {
            return L.T("Не удалось проверить обновления");
        }
    }

    public void RestartAndApply() => _manager.ApplyUpdatesAndRestart(_ready!.TargetFullRelease);

    /// <summary>Installs a downloaded update after the app quits.</summary>
    public void ApplyOnExit()
    {
        if (_ready is not null) _manager.WaitExitThenApplyUpdates(_ready.TargetFullRelease, silent: true, restart: false);
    }
}
