using System.Runtime.CompilerServices;
using System.Runtime.InteropServices;

namespace TorrMoz.Core;

/// <summary>ITorrentEngine backed by libtransmission. The lock only guards closing the session.</summary>
public sealed unsafe class TransmissionEngine : ITorrentEngine
{
    private readonly Lock _gate = new();
    private nint _session;
    private GCHandle _self;

    public event Action<int, EngineEventKind>? Event;

    public TransmissionEngine(string configDirectory, string downloadDirectory, bool restoreTorrents = true)
    {
        _session = Native.te_session_open(configDirectory, downloadDirectory);
        if (_session == 0) throw new EngineException($"Could not start the torrent engine in {configDirectory}");
        _self = GCHandle.Alloc(this);
        Native.te_session_set_event_callback(_session, &OnEvent, GCHandle.ToIntPtr(_self));
        if (restoreTorrents) Native.te_session_load_torrents(_session);
    }

    [UnmanagedCallersOnly]
    private static void OnEvent(int id, int kind, nint context)
    {
        try
        {
            if (GCHandle.FromIntPtr(context).Target is TransmissionEngine engine)
                engine.Event?.Invoke(id, (EngineEventKind)kind);
        }
        catch
        {
            // An exception must never cross into native code.
        }
    }

    public void Dispose()
    {
        nint session;
        lock (_gate)
        {
            session = _session;
            _session = 0;
        }
        if (session == 0) return;
        Native.te_session_set_event_callback(session, null, 0);
        Native.te_session_close(session);
        _self.Free();
    }

    public int AddMagnet(string link, string? downloadDirectory, bool paused) => With(session =>
        Added(Native.te_add_magnet(session, link, downloadDirectory, Flag(paused), out var error), error));

    public int AddTorrentFile(string path, string? downloadDirectory, bool paused) => With(session =>
        Added(Native.te_add_torrent_file(session, path, downloadDirectory, Flag(paused), out var error), error));

    private static int Added(int id, nint error)
    {
        var message = Native.Take(error);
        return id > 0 ? id : throw new EngineException(message ?? "The torrent could not be added");
    }

    public IReadOnlyList<TorrentSnapshot> Torrents()
    {
        lock (_gate)
        {
            if (_session == 0) return [];
            var count = (int)Native.te_torrent_ids(_session, null, 0);
            if (count == 0) return [];
            var ids = new int[count];
            int total;
            fixed (int* p = ids) total = (int)Native.te_torrent_ids(_session, p, (nuint)count);
            var result = new List<TorrentSnapshot>(count);
            foreach (var id in ids.Take(Math.Min(total, count)))
                if (Read(_session, id) is { } snapshot) result.Add(snapshot);
            return result;
        }
    }

    public TorrentSnapshot? Snapshot(int id)
    {
        lock (_gate) return _session == 0 ? null : Read(_session, id);
    }

    private static TorrentSnapshot? Read(nint session, int id)
    {
        if (Native.te_torrent_stat(session, id, out var s) == 0) return null;
        var error = s.ErrorKind != 0 ? Native.Take(Native.te_torrent_error_string(session, id)) : null;
        return new TorrentSnapshot
        {
            Id = id,
            Name = Native.Take(Native.te_torrent_name(session, id)) ?? "",
            Status = StatusOf(s.Activity, s.ErrorKind, s.HasMetadata != 0, s.PercentDone),
            Progress = s.PercentDone,
            MetadataProgress = s.MetadataProgress,
            CheckProgress = s.RecheckProgress,
            DownloadSpeed = s.DownBytesPerSec,
            UploadSpeed = s.UpBytesPerSec,
            Eta = s.EtaSeconds >= 0 ? s.EtaSeconds : null,
            SizeWhenDone = (long)s.SizeWhenDone,
            LeftUntilDone = (long)s.LeftUntilDone,
            Ratio = s.Ratio,
            PeersConnected = (int)s.PeersConnected,
            ErrorMessage = string.IsNullOrEmpty(error) ? null : error,
            DownloadDirectory = Native.Take(Native.te_torrent_download_dir(session, id)) ?? "",
        };
    }

    internal static TorrentStatus StatusOf(int activity, int errorKind, bool hasMetadata, float done)
    {
        // Tracker errors are only warnings: DHT and PEX usually keep the download going.
        if (errorKind == 3) return TorrentStatus.Error;
        return activity switch
        {
            0 => hasMetadata && done >= 1 ? TorrentStatus.Finished : TorrentStatus.Paused,
            1 or 2 => TorrentStatus.Checking,
            3 or 5 => TorrentStatus.Queued,
            6 => TorrentStatus.Seeding,
            _ => hasMetadata ? TorrentStatus.Downloading : TorrentStatus.FetchingMetadata,
        };
    }

    public IReadOnlyList<TorrentFile> Files(int id)
    {
        lock (_gate)
        {
            if (_session == 0) return [];
            var count = (int)Native.te_torrent_file_count(_session, id);
            var files = new List<TorrentFile>(count);
            for (var i = 0; i < count; i++)
            {
                if (Native.te_torrent_file(_session, id, (nuint)i, out var f, out var name) == 0) continue;
                files.Add(new TorrentFile(i, Native.Take(name) ?? "", (long)f.Length, f.Wanted != 0));
            }
            return files;
        }
    }

    public void SetFilesWanted(int id, IReadOnlyList<int> indices, bool wanted)
    {
        if (indices.Count == 0) return;
        var raw = indices.Select(i => (uint)i).ToArray();
        Do(session =>
        {
            fixed (uint* p = raw) Native.te_torrent_set_files_wanted(session, id, p, (nuint)raw.Length, Flag(wanted));
        });
    }

    public string? MagnetLink(int id)
    {
        lock (_gate) return _session == 0 ? null : Native.Take(Native.te_torrent_magnet(_session, id));
    }

    public void SetDownloadDirectory(int id, string directory) => Do(s => Native.te_torrent_set_download_dir(s, id, directory));
    public void Verify(int id) => Do(s => Native.te_torrent_verify(s, id));
    public void Start(int id) => Do(s => Native.te_torrent_start(s, id));
    public void Stop(int id) => Do(s => Native.te_torrent_stop(s, id));
    public void Remove(int id) => Do(s => Native.te_torrent_remove(s, id));

    public void SetSpeedLimit(SpeedLimit? limit) => Do(s => Native.te_session_set_speed_limit(
        s, Flag(limit is not null), (uint)(limit?.DownloadKBps ?? 0), (uint)(limit?.UploadKBps ?? 0)));

    public void SetDefaultDownloadDirectory(string directory) => Do(s => Native.te_session_set_download_dir(s, directory));

    private static byte Flag(bool value) => value ? (byte)1 : (byte)0;

    private T With<T>(Func<nint, T> body)
    {
        lock (_gate)
        {
            if (_session == 0) throw new EngineException("The torrent engine is closed");
            return body(_session);
        }
    }

    private void Do(Action<nint> body)
    {
        lock (_gate)
        {
            if (_session != 0) body(_session);
        }
    }
}
