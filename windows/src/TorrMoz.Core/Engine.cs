namespace TorrMoz.Core;

public enum TorrentStatus { FetchingMetadata, Checking, Queued, Downloading, Seeding, Paused, Finished, Error }

public enum EngineEventKind { MetadataReady = 1, Completed = 2 }

public readonly record struct SpeedLimit(int DownloadKBps, int UploadKBps);

public sealed record TorrentSnapshot
{
    public required int Id { get; init; }
    public string Name { get; init; } = "";
    public TorrentStatus Status { get; init; }
    /// <summary>0...1, of the wanted files.</summary>
    public double Progress { get; init; }
    public double MetadataProgress { get; init; }
    public double CheckProgress { get; init; }
    public double DownloadSpeed { get; init; }
    public double UploadSpeed { get; init; }
    /// <summary>Seconds; null when unknown.</summary>
    public double? Eta { get; init; }
    public long SizeWhenDone { get; init; }
    public long LeftUntilDone { get; init; }
    public double Ratio { get; init; }
    public int PeersConnected { get; init; }
    public string? ErrorMessage { get; init; }
    public string DownloadDirectory { get; init; } = "";

    public long DownloadedBytes => SizeWhenDone - Math.Min(LeftUntilDone, SizeWhenDone);
    /// <summary>File or folder of the torrent on disk.</summary>
    public string ContentPath => Path.Combine(DownloadDirectory, Name);
}

/// <summary>Path is relative to the download folder, with '/' separators.</summary>
public sealed record TorrentFile(int Index, string Path, long Length, bool Wanted);

public sealed class EngineException(string message) : Exception(message);

/// <summary>The torrent engine as the app sees it (same contract as the Mac app).</summary>
public interface ITorrentEngine : IDisposable
{
    /// <summary>Raised on an engine thread.</summary>
    event Action<int, EngineEventKind>? Event;

    int AddMagnet(string link, string? downloadDirectory, bool paused);
    int AddTorrentFile(string path, string? downloadDirectory, bool paused);
    IReadOnlyList<TorrentSnapshot> Torrents();
    TorrentSnapshot? Snapshot(int id);
    IReadOnlyList<TorrentFile> Files(int id);
    void SetFilesWanted(int id, IReadOnlyList<int> indices, bool wanted);
    string? MagnetLink(int id);
    void SetDownloadDirectory(int id, string directory);
    void Verify(int id);
    void Start(int id);
    void Stop(int id);
    /// <summary>Removes the torrent from the list. Data files are not touched.</summary>
    void Remove(int id);
    void SetSpeedLimit(SpeedLimit? limit);
    void SetDefaultDownloadDirectory(string directory);
}
