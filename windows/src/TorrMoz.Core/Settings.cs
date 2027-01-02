using System.Text.Json;

namespace TorrMoz.Core;

public enum Accent { Indigo, Blue, Teal, Orange }

/// <summary>User settings, kept in app.json. Everything works with the defaults.</summary>
public sealed class Settings
{
    public string DownloadFolder { get; set; } = DefaultDownloads();
    public bool ShowAddWindow { get; set; } = true;
    /// <summary>MB/s, 1 MB = 1 000 000 bytes.</summary>
    public double LimitDownloadMBps { get; set; } = 1;
    /// <summary>kB/s.</summary>
    public int LimitUploadKBps { get; set; } = 250;
    public bool SeedAfterDownload { get; set; } = true;
    public bool PreventSleep { get; set; } = true;
    public Accent Accent { get; set; } = Accent.Indigo;
    public bool GroupByType { get; set; }
    public bool LimitEnabled { get; set; }
    /// <summary>Most recent first, at most 5.</summary>
    public List<string> RecentFolders { get; set; } = [];
    public bool ShowTrayIcon { get; set; } = true;
    public bool AskedToBeDefaultApp { get; set; }
    public bool AutomaticUpdates { get; set; } = true;

    private string? _path;

    public SpeedLimit SpeedLimit => new(
        Math.Max(1, (int)Math.Round(Math.Min(LimitDownloadMBps, 100_000) * 1000)),
        Math.Max(1, LimitUploadKBps));

    public static Settings Load(string path)
    {
        Settings? settings = null;
        try
        {
            if (File.Exists(path)) settings = JsonSerializer.Deserialize<Settings>(File.ReadAllText(path));
        }
        catch (Exception e) when (e is IOException or JsonException or UnauthorizedAccessException)
        {
            // A damaged settings file must not stop the app: start with the defaults.
        }
        settings ??= new Settings();
        settings._path = path;
        return settings;
    }

    public void Save()
    {
        if (_path is null) return;
        try
        {
            Directory.CreateDirectory(Path.GetDirectoryName(_path)!);
            var temp = _path + ".tmp";
            File.WriteAllText(temp, JsonSerializer.Serialize(this, new JsonSerializerOptions { WriteIndented = true }));
            File.Move(temp, _path, overwrite: true);
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException)
        {
        }
    }

    public void Remember(string folder)
    {
        RecentFolders.RemoveAll(f => SamePath(f, folder));
        RecentFolders.Insert(0, folder);
        if (RecentFolders.Count > 5) RecentFolders.RemoveRange(5, RecentFolders.Count - 5);
    }

    /// <summary>The default folder plus recent ones, without duplicates.</summary>
    public IReadOnlyList<string> FolderChoices =>
        RecentFolders.Prepend(DownloadFolder).Distinct(PathComparer).ToList();

    public static StringComparer PathComparer => OperatingSystem.IsWindows() ? StringComparer.OrdinalIgnoreCase : StringComparer.Ordinal;

    public static bool SamePath(string a, string b) => PathComparer.Equals(
        Path.TrimEndingDirectorySeparator(Path.GetFullPath(a)), Path.TrimEndingDirectorySeparator(Path.GetFullPath(b)));

    private static string DefaultDownloads() =>
        Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), "Downloads");
}
