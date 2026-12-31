namespace TorrMoz.Core;

/// <summary>
/// One torrent waiting in the add window. It is already in the engine, paused, so its
/// file list is real; "Cancel" removes it again.
/// </summary>
public sealed class AddRequest(int torrentId, bool isMagnet, string name, string folder)
{
    public int TorrentId { get; } = torrentId;
    public bool IsMagnet { get; } = isMagnet;
    public string Name { get; private set; } = name;
    public IReadOnlyList<TorrentFile> Files { get; private set; } = [];
    public bool[] Wanted { get; private set; } = [];
    public string Folder { get; set; } = folder;
    public bool HasMetadata { get; private set; }
    /// <summary>"Create a subfolder" is ticked.</summary>
    public bool Subfolder { get; set; }

    /// <summary>
    /// The name of the subfolder on offer: only for a single file. A torrent with several
    /// files already keeps them in its own folder, <see cref="OwnFolder"/>.
    /// </summary>
    public string? SubfolderName
    {
        get
        {
            if (Files.Count != 1 || Files[0].Path.Contains('/')) return null;
            var file = Files[0].Path;
            var name = System.IO.Path.GetFileNameWithoutExtension(file).TrimEnd(' ', '.');
            // Without an extension the folder would get the file's own name; inside it that is fine.
            return name.Length > 0 ? name : null;
        }
    }

    public string? OwnFolder => Files.Count > 0 && Files[0].Path.Split('/') is { Length: > 1 } parts ? parts[0] : null;

    public string Destination =>
        Subfolder && SubfolderName is { } name ? System.IO.Path.Combine(Folder, name) : Folder;
    public HashSet<string> Expanded { get; } = [];

    /// <summary>The file list arrived (at once for .torrent files, later for magnet links).</summary>
    public event Action? Loaded;

    public void Load(string name, IReadOnlyList<TorrentFile> files)
    {
        Name = name;
        Files = files;
        Wanted = files.Select(f => f.Wanted).ToArray();
        HasMetadata = true;
        // Folders start open unless the list is long; then only the first level is open.
        Expanded.Clear();
        foreach (var row in Tree(expandAll: true))
            if (row.IsFolder && (files.Count <= 60 || row.Depth == 0)) Expanded.Add(row.Key);
        Loaded?.Invoke();
    }

    public long TotalBytes => Files.Sum(f => f.Length);
    public long SelectedBytes => Files.Where((_, i) => Wanted[i]).Sum(f => f.Length);
    public int SelectedCount => Wanted.Count(w => w);
    public int[] UnwantedIndices => Enumerable.Range(0, Wanted.Length).Where(i => !Wanted[i]).ToArray();
    public int FolderCount => Tree(expandAll: true).Count(r => r.IsFolder);

    public void SetWanted(IEnumerable<int> indices, bool value)
    {
        foreach (var i in indices)
            if (i >= 0 && i < Wanted.Length) Wanted[i] = value;
    }

    /// <summary>true, false or null for "partly".</summary>
    public bool? CheckState(IReadOnlyList<int> indices)
    {
        var count = indices.Count(i => Wanted[i]);
        return count == 0 ? false : count == indices.Count ? true : null;
    }

    public sealed record Row(string Key, string Name, int Depth, bool IsFolder, IReadOnlyList<int> Indices, long Size);

    private sealed class Node
    {
        public readonly Dictionary<string, Node> Folders = [];
        public readonly List<string> Order = [];
        public readonly List<(string Name, int Index)> Files = [];
        public IEnumerable<int> All => Files.Select(f => f.Index).Concat(Order.SelectMany(n => Folders[n].All));
    }

    /// <summary>Visible rows: folders first, then files, nested by path.</summary>
    public List<Row> Tree(bool expandAll = false)
    {
        var paths = Files.Select(f => f.Path.Split('/', StringSplitOptions.RemoveEmptyEntries)).ToList();
        // Multi-file torrents put everything under one folder named like the torrent; skip it.
        var dropRoot = paths.Count > 1 && paths.All(p => p.Length > 1) && paths.Select(p => p[0]).Distinct().Count() == 1;

        var root = new Node();
        for (var index = 0; index < paths.Count; index++)
        {
            var parts = dropRoot ? paths[index][1..] : paths[index];
            var node = root;
            foreach (var folder in parts[..^1])
            {
                if (!node.Folders.TryGetValue(folder, out var child))
                {
                    child = node.Folders[folder] = new Node();
                    node.Order.Add(folder);
                }
                node = child;
            }
            node.Files.Add((parts[^1], index));
        }

        var rows = new List<Row>();
        void Walk(Node node, string path, int depth)
        {
            foreach (var folder in node.Order)
            {
                var child = node.Folders[folder];
                var key = path + "/" + folder;
                var all = child.All.ToArray();
                rows.Add(new Row(key, folder, depth, true, all, all.Sum(i => Files[i].Length)));
                if (expandAll || Expanded.Contains(key)) Walk(child, key, depth + 1);
            }
            foreach (var file in node.Files)
                rows.Add(new Row($"#{file.Index}", file.Name, depth, false, [file.Index], Files[file.Index].Length));
        }
        Walk(root, "", 0);
        return rows;
    }
}
