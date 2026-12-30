namespace TorrMoz.Core;

/// <summary>Everything the model needs from the operating system.</summary>
public interface IPlatform
{
    /// <summary>Moves a file or folder to the Recycle Bin. Throws if that fails.</summary>
    void MoveToTrash(string path);
    void SetKeepAwake(bool keepAwake);
    void Notify(string title, string body, string? revealPath);
}

public static class Trash
{
    /// <summary>
    /// The torrent's own file or folder inside the download folder, never that folder
    /// itself. Built from the file list: Windows renames characters it can't store.
    /// </summary>
    public static IReadOnlyList<string> Targets(string downloadDirectory, IReadOnlyList<TorrentFile> files)
    {
        if (files.Count == 0 || string.IsNullOrEmpty(downloadDirectory) || !Path.IsPathFullyQualified(downloadDirectory))
            return [];
        var tops = files.Select(f => f.Path.Split('/', '\\')[0]).Distinct().ToList();
        if (tops.Count != 1) return [];
        var top = tops[0];
        if (top is "" or "." or ".." || Path.IsPathRooted(top) || top.Contains(':')) return [];
        var content = Path.Combine(downloadDirectory, top);
        // A single unfinished file sits on disk with a ".part" suffix.
        return files.Count == 1 ? [content, content + ".part"] : [content];
    }
}
