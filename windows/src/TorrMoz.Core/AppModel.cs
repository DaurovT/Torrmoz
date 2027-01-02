namespace TorrMoz.Core;

public enum Filter { All, Active, Done }

public sealed record DeleteRequest(IReadOnlyList<int> Ids, string Title, string Message);

/// <summary>
/// App state and every user action. All members are used from the UI thread;
/// <c>post</c> brings engine events and background results back to it.
/// </summary>
public sealed class AppModel : IDisposable
{
    public Settings Settings { get; }
    private readonly ITorrentEngine _engine;
    private readonly IPlatform _platform;
    private readonly Action<Action> _post;

    public IReadOnlyList<TorrentItem> Items { get; private set; } = [];
    public Filter Filter { get; private set; } = Filter.All;
    public HashSet<int> Selection { get; } = [];
    /// <summary>Total download speed for the last 60 seconds, oldest first.</summary>
    public double[] DownHistory { get; } = new double[60];
    public double TotalDown { get; private set; }
    public double TotalUp { get; private set; }
    public long? FreeSpace { get; private set; }
    public List<AddRequest> AddQueue { get; } = [];
    public int? Highlighted { get; private set; }

    /// <summary>State changed: redraw.</summary>
    public event Action? Changed;
    public event Action<string>? Alert;
    public event Action<DeleteRequest>? ConfirmDelete;
    public event Action? WindowRequested;
    /// <summary>A new torrent is waiting for the add window.</summary>
    public event Action<AddRequest>? AddRequested;

    private readonly Dictionary<int, ItemStatus> _lastStatus = [];
    private readonly HashSet<int> _waitingForFolder = [];
    private readonly Dictionary<int, ItemKind> _kinds = [];
    private readonly Dictionary<int, Category> _categories = [];
    private bool _disposed;
    /// <summary>The engine removes asynchronously; hide these until they are gone (ids are not reused).</summary>
    private readonly HashSet<int> _removed = [];

    public AppModel(ITorrentEngine engine, Settings settings, IPlatform platform, Action<Action> post)
    {
        (_engine, Settings, _platform, _post) = (engine, settings, platform, post);
        _engine.Event += (id, kind) => _post(() => Handle(id, kind));
        _engine.SetSpeedLimit(Settings.LimitEnabled ? Settings.SpeedLimit : null);
    }

    public void Dispose()
    {
        if (_disposed) return;
        _disposed = true;
        _platform.SetKeepAwake(false);
        _engine.Dispose();
    }

    // Reading

    public bool Includes(Filter filter, TorrentItem item) => filter switch
    {
        Filter.Active => !item.IsComplete,
        Filter.Done => item.IsComplete,
        _ => true,
    };

    /// <summary>The list as shown: newest first, and by category first if grouping is on.</summary>
    public IEnumerable<TorrentItem> VisibleItems
    {
        get
        {
            var shown = Items.Where(i => Includes(Filter, i));
            return Settings.GroupByType ? shown.OrderBy(i => i.Category) : shown;
        }
    }
    public int Count(Filter filter) => Items.Count(i => Includes(filter, i));
    public int DownloadingCount => Items.Count(i => i.Status is ItemStatus.Downloading or ItemStatus.Metadata);
    public bool HasRunning => Items.Any(i => i.IsRunning);

    /// <summary>Progress of everything not yet downloaded, 0...1 (tray icon).</summary>
    public double OverallProgress
    {
        get
        {
            var unfinished = Items.Where(i => !i.IsComplete).ToList();
            double wanted = unfinished.Sum(i => (double)i.SizeWhenDone);
            double left = unfinished.Sum(i => (double)Math.Min(i.LeftUntilDone, i.SizeWhenDone));
            return wanted > 0 ? (wanted - left) / wanted : Items.Count == 0 ? 0 : 1;
        }
    }

    public TorrentItem? Item(int id) => Items.FirstOrDefault(i => i.Id == id);

    public void SetFilter(Filter filter)
    {
        Filter = filter;
        Selection.RemoveWhere(id => Item(id) is not { } item || !Includes(filter, item));
        Changed?.Invoke();
    }

    /// <summary>Called once a second.</summary>
    public void Refresh()
    {
        if (_disposed) return;
        var snapshots = _engine.Torrents();

        foreach (var request in AddQueue.Where(r => !r.HasMetadata).ToList())
            if (snapshots.FirstOrDefault(s => s.Id == request.TorrentId) is { MetadataProgress: >= 1 })
                MetadataArrived(request);

        var pending = AddQueue.Select(r => r.TorrentId).ToHashSet();
        var all = snapshots.Where(s => !pending.Contains(s.Id) && !_removed.Contains(s.Id))
            .Select(s => TorrentItem.From(s, KindOf(s)) with { Category = CategoryOf(s) })
            .OrderByDescending(i => i.Id)
            .ToList();

        foreach (var item in all.Where(i => i.Status == ItemStatus.Error))
        {
            if (_lastStatus.TryGetValue(item.Id, out var before) && before != ItemStatus.Error)
                _platform.Notify(L.T("Загрузка остановилась"), $"{item.Name}: {item.Detail}", null);
            if (!Directory.Exists(item.DownloadDirectory)) _waitingForFolder.Add(item.Id);
        }
        _lastStatus.Clear();
        foreach (var item in all) _lastStatus[item.Id] = item.Status;
        Items = all;
        RetryWaitingForFolder();

        TotalDown = all.Sum(i => i.DownloadSpeed);
        TotalUp = all.Sum(i => i.UploadSpeed);
        Array.Copy(DownHistory, 1, DownHistory, 0, DownHistory.Length - 1);
        DownHistory[^1] = TotalDown;
        FreeSpace = ErrorText.FreeSpace(Settings.DownloadFolder);

        Selection.IntersectWith(all.Select(i => i.Id));
        _platform.SetKeepAwake(Settings.PreventSleep && DownloadingCount > 0);
        Changed?.Invoke();
    }

    private Category CategoryOf(TorrentSnapshot snapshot)
    {
        if (_categories.TryGetValue(snapshot.Id, out var known)) return known;
        if (snapshot.MetadataProgress < 1 || _engine.Files(snapshot.Id) is not { Count: > 0 } files) return Category.Other;
        return _categories[snapshot.Id] = Categories.Of(files);
    }

    private ItemKind? KindOf(TorrentSnapshot snapshot)
    {
        if (_kinds.TryGetValue(snapshot.Id, out var known)) return known;
        if (snapshot.MetadataProgress < 1 || _engine.Files(snapshot.Id).MaxBy(f => f.Length) is not { } biggest) return null;
        return _kinds[snapshot.Id] = TorrentItem.KindOf(biggest.Path);
    }

    private void Handle(int id, EngineEventKind kind)
    {
        if (_disposed) return;
        if (kind == EngineEventKind.MetadataReady)
        {
            if (AddQueue.FirstOrDefault(r => r.TorrentId == id) is { } request) MetadataArrived(request);
        }
        else if (_engine.Snapshot(id) is { } snapshot)
        {
            if (!Settings.SeedAfterDownload) _engine.Stop(id);
            _platform.Notify(L.T("Загрузка завершена"), $"{snapshot.Name}  ·  {Format.Size(snapshot.SizeWhenDone)}", snapshot.ContentPath);
            Refresh();
        }
    }

    /// <summary>A magnet link got its file list: hold the download until the user picks files.</summary>
    private void MetadataArrived(AddRequest request)
    {
        if (request.HasMetadata) return;
        _engine.Stop(request.TorrentId);
        var name = _engine.Snapshot(request.TorrentId)?.Name ?? request.Name;
        request.Load(name, _engine.Files(request.TorrentId));
    }

    // Adding

    /// <summary>Accepts .torrent paths and magnet links.</summary>
    public void Open(IEnumerable<string> sources)
    {
        foreach (var source in sources)
        {
            if (source.StartsWith("magnet:", StringComparison.OrdinalIgnoreCase)) Add(source, isMagnet: true);
            else if (source.EndsWith(".torrent", StringComparison.OrdinalIgnoreCase)) Add(source, isMagnet: false);
        }
    }

    /// <summary>Magnet links found in clipboard text.</summary>
    public void Paste(string? text)
    {
        var links = (text ?? "").Split((char[]?)null, StringSplitOptions.RemoveEmptyEntries)
            .Where(s => s.StartsWith("magnet:", StringComparison.OrdinalIgnoreCase)).ToList();
        if (links.Count == 0) Alert?.Invoke(L.T("В буфере обмена нет magnet-ссылки"));
        Open(links);
    }

    private void Add(string source, bool isMagnet)
    {
        var known = Items.Select(i => i.Id).ToHashSet();
        var pending = AddQueue.Select(r => r.TorrentId).ToHashSet();
        var interactive = Settings.ShowAddWindow;
        try
        {
            // A magnet must run to fetch its file list; it is paused once the list arrives.
            var id = isMagnet
                ? _engine.AddMagnet(source, Settings.DownloadFolder, paused: false)
                : _engine.AddTorrentFile(source, Settings.DownloadFolder, paused: interactive);
            if (known.Contains(id))
            {
                ShowDuplicate(id);
                return;
            }
            if (pending.Contains(id)) return;
            if (!interactive)
            {
                _engine.Start(id);
                Refresh();
                return;
            }
            var snapshot = _engine.Snapshot(id);
            var name = snapshot is null ? L.T("Без названия") : ReadableName(snapshot.Name, isMagnet);
            var request = new AddRequest(id, isMagnet, name, Settings.DownloadFolder);
            if (snapshot is { MetadataProgress: >= 1 })
            {
                if (isMagnet) _engine.Stop(id);
                request.Load(snapshot.Name, _engine.Files(id));
            }
            AddQueue.Add(request);
            WindowRequested?.Invoke();
            AddRequested?.Invoke(request);
        }
        catch (EngineException)
        {
            WindowRequested?.Invoke();
            Alert?.Invoke(L.T(isMagnet ? "Ссылка не похожа на magnet" : "Файл не похож на торрент"));
        }
    }

    /// <summary>Magnet "dn" comes URL-encoded until the real name arrives.</summary>
    public static string ReadableName(string name, bool isMagnet) =>
        isMagnet ? Uri.UnescapeDataString(name.Replace('+', ' ')) : name;

    public void Confirm(AddRequest request)
    {
        if (!AddQueue.Remove(request)) return;
        var id = request.TorrentId;
        if (request.HasMetadata) _engine.SetFilesWanted(id, request.UnwantedIndices, wanted: false);
        if (!Settings.SamePath(request.Destination, Settings.DownloadFolder)) _engine.SetDownloadDirectory(id, request.Destination);
        Settings.Remember(request.Folder);
        Settings.Save();
        _engine.Start(id);
        Filter = Filter.All;
        Refresh();
        Selection.Clear();
        Selection.Add(id);
        Changed?.Invoke();
    }

    public void Cancel(AddRequest request)
    {
        if (!AddQueue.Remove(request)) return;
        if (request.IsMagnet && request.HasMetadata) RemoveWithFiles(request.TorrentId, request.Name);
        else Forget(request.TorrentId);
        Refresh();
    }

    private void ShowDuplicate(int id)
    {
        Filter = Filter.All;
        Selection.Clear();
        Selection.Add(id);
        Highlighted = id;
        WindowRequested?.Invoke();
        Changed?.Invoke();
        _ = Task.Delay(2000).ContinueWith(_ => _post(() =>
        {
            if (Highlighted != id) return;
            Highlighted = null;
            Changed?.Invoke();
        }), TaskScheduler.Default);
    }

    // Actions

    public void Primary(int id)
    {
        if (Item(id) is not { } item) return;
        if (item.Action == PrimaryAction.Pause) _engine.Stop(id);
        else if (item.Action == PrimaryAction.Resume) _engine.Start(id);
        else Retry(id);
        Refresh();
    }

    public void Retry(int id)
    {
        if (Item(id) is not { } item) return;
        if (item.NeedsVerify) _engine.Verify(id);
        _engine.Start(id);
        _waitingForFolder.Remove(id);
    }

    /// <summary>Pause the selection if anything in it runs, otherwise resume it.</summary>
    public void TogglePause(IReadOnlyCollection<int> ids)
    {
        var chosen = Items.Where(i => ids.Contains(i.Id)).ToList();
        if (chosen.Any(i => i.IsRunning))
        {
            foreach (var item in chosen.Where(i => i.IsRunning)) _engine.Stop(item.Id);
        }
        else
        {
            foreach (var item in chosen)
            {
                if (item.Status == ItemStatus.Error) Retry(item.Id);
                else _engine.Start(item.Id);
            }
        }
        Refresh();
    }

    public void PauseOrResumeAll()
    {
        if (HasRunning)
        {
            foreach (var item in Items.Where(i => i.IsRunning)) _engine.Stop(item.Id);
        }
        else
        {
            foreach (var item in Items.Where(i => i.Status == ItemStatus.Paused)) _engine.Start(item.Id);
        }
        Refresh();
    }

    public string MagnetLinks(IReadOnlyCollection<int> ids) => string.Join(Environment.NewLine,
        Items.Where(i => ids.Contains(i.Id)).Select(i => _engine.MagnetLink(i.Id)).Where(l => l is not null));

    public void RequestRemove(IReadOnlyCollection<int> ids, bool withFiles)
    {
        var chosen = Items.Where(i => ids.Contains(i.Id)).ToList();
        if (chosen.Count == 0) return;
        if (!withFiles)
        {
            Remove(chosen.Select(i => i.Id).ToList(), withFiles: false);
            return;
        }
        var size = Format.Size(chosen.Sum(i => (double)(i.SizeWhenDone - Math.Min(i.LeftUntilDone, i.SizeWhenDone))));
        var one = chosen.Count == 1;
        ConfirmDelete?.Invoke(new DeleteRequest(
            chosen.Select(i => i.Id).ToList(),
            one ? L.T("Удалить «{0}» вместе с файлами?", chosen[0].Name)
                : L.T("Удалить {0} вместе с файлами?", Plural.Torrents(chosen.Count)),
            L.T(one ? "{0} файлов будут перемещены в корзину. Торрент пропадёт из списка."
                    : "{0} файлов будут перемещены в корзину. Торренты пропадут из списка.", size)));
    }

    /// <summary>Background work that moves deleted files to the Recycle Bin.</summary>
    public Task PendingDeletion { get; private set; } = Task.CompletedTask;

    public void Remove(IReadOnlyList<int> ids, bool withFiles)
    {
        foreach (var id in ids)
        {
            if (withFiles) RemoveWithFiles(id, Item(id)?.Name ?? id.ToString());
            else Forget(id);
            Selection.Remove(id);
        }
        Refresh();
    }

    private void Forget(int id)
    {
        _removed.Add(id);
        _engine.Remove(id);
    }

    private void RemoveWithFiles(int id, string name)
    {
        var snapshot = _engine.Snapshot(id);
        var targets = snapshot is null ? [] : Trash.Targets(snapshot.DownloadDirectory, _engine.Files(id));
        Forget(id);
        if (targets.Count == 0) return;
        var previous = PendingDeletion;
        PendingDeletion = Task.Run(async () =>
        {
            await previous;
            foreach (var path in targets)
            {
                // Removal is asynchronous and Windows won't move files that are still open.
                for (var attempt = 1; File.Exists(path) || Directory.Exists(path); attempt++)
                {
                    await Task.Delay(300);
                    try
                    {
                        _platform.MoveToTrash(path);
                        break;
                    }
                    catch (Exception e) when (e is IOException or UnauthorizedAccessException)
                    {
                        if (attempt < 20) continue;
                        _post(() => Alert?.Invoke(L.T("Не удалось переместить в корзину: {0}", name)));
                        break;
                    }
                }
            }
        });
    }

    // Speed limit and settings

    public void ToggleLimit()
    {
        Settings.LimitEnabled = !Settings.LimitEnabled;
        SettingsChanged();
    }

    public void SettingsChanged()
    {
        _engine.SetSpeedLimit(Settings.LimitEnabled ? Settings.SpeedLimit : null);
        _engine.SetDefaultDownloadDirectory(Settings.DownloadFolder);
        Settings.Save();
        Changed?.Invoke();
    }

    private void RetryWaitingForFolder()
    {
        foreach (var id in _waitingForFolder.ToList())
        {
            if (Item(id) is not { } item) _waitingForFolder.Remove(id);
            else if (Directory.Exists(item.DownloadDirectory))
            {
                _waitingForFolder.Remove(id);
                _engine.Start(id);
            }
        }
    }
}
