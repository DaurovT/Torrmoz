using System.Security.Cryptography;
using System.Text;
using TorrMoz.Core;
using Xunit;


namespace TorrMoz.Tests;

public sealed class TempFolder : IDisposable
{
    public string Path { get; } = System.IO.Path.Combine(System.IO.Path.GetTempPath(), "torrmoz-tests-" + Guid.NewGuid().ToString("N"));
    public TempFolder() => Directory.CreateDirectory(Path);
    public void Dispose()
    {
        try { Directory.Delete(Path, true); } catch (IOException) { }
    }
}

public sealed class FakePlatform(string trash) : IPlatform
{
    public List<string> Trashed { get; } = [];
    public void MoveToTrash(string path)
    {
        var target = Path.Combine(trash, Path.GetFileName(path));
        if (Directory.Exists(path)) Directory.Move(path, target);
        else File.Move(path, target);
        Trashed.Add(path);
    }
    public void SetKeepAwake(bool keepAwake) { }
    public void Notify(string title, string body, string? revealPath) { }
}

/// <summary>Writes a .torrent file and, optionally, its data.</summary>
public static class Torrents
{
    public static string Create(string torrentPath, string name, (string Path, byte[] Data)[] files, string? dataFolder)
    {
        const int piece = 32768;
        var all = files.SelectMany(f => f.Data).ToArray();
        var hashes = new MemoryStream();
        for (var offset = 0; offset < all.Length; offset += piece)
            hashes.Write(SHA1.HashData(all.AsSpan(offset, Math.Min(piece, all.Length - offset))));

        var info = new SortedDictionary<string, object>(StringComparer.Ordinal)
        {
            ["files"] = files.Select(f => (object)new SortedDictionary<string, object>(StringComparer.Ordinal)
            {
                ["length"] = (long)f.Data.Length,
                ["path"] = f.Path.Split('/').Cast<object>().ToList(),
            }).ToList(),
            ["name"] = name,
            ["piece length"] = (long)piece,
            ["pieces"] = hashes.ToArray(),
        };
        var output = new MemoryStream();
        Write(output, new SortedDictionary<string, object>(StringComparer.Ordinal) { ["info"] = info });
        File.WriteAllBytes(torrentPath, output.ToArray());

        if (dataFolder is not null)
            foreach (var (path, data) in files)
            {
                var full = Path.Combine([dataFolder, name, .. path.Split('/')]);
                Directory.CreateDirectory(Path.GetDirectoryName(full)!);
                File.WriteAllBytes(full, data);
            }
        return torrentPath;
    }

    private static void Write(Stream s, object value)
    {
        void Text(string t) => s.Write(Encoding.UTF8.GetBytes(t));
        switch (value)
        {
            case long n: Text($"i{n}e"); break;
            case string t: Write(s, Encoding.UTF8.GetBytes(t)); break;
            case byte[] b: Text($"{b.Length}:"); s.Write(b); break;
            case List<object> list: Text("l"); list.ForEach(v => Write(s, v)); Text("e"); break;
            case SortedDictionary<string, object> map:
                Text("d");
                foreach (var (k, v) in map) { Write(s, k); Write(s, v); }
                Text("e");
                break;
        }
    }
}

public class FormattingTests
{
    [Fact]
    public void RussianNumbersAndUnits()
    {
        L.IsRussian = true;
        Assert.Equal("3,7 ГБ", Format.Size(3_700_000_000));
        Assert.Equal("8,2 МБ/с", Format.Speed(8_200_000));
        Assert.Equal("0 КБ/с", Format.Speed(0));
        Assert.Equal("1 МБ/с", Format.Limit(1000));
        Assert.Equal("1 ч 10 мин", Format.Duration(70 * 60));
        Assert.Equal("99%", Format.Percent(0.999));
        Assert.Equal("21 торрент", Plural.Torrents(21));
        Assert.Equal("12 торрентов", Plural.Torrents(12));
        Assert.Equal("найдено 3 пира", Plural.Peers(3));
    }

    [Fact]
    public void English()
    {
        L.IsRussian = false;
        try
        {
            Assert.Equal("3.7 GB", Format.Size(3_700_000_000));
            Assert.Equal("5 min left", L.T("осталось {0}", Format.Duration(300)));
        }
        finally { L.IsRussian = true; }
    }

    [Fact]
    public void EveryPlaceholderSurvivesTranslation()
    {
        foreach (var (ru, en) in L.English)
            for (var i = 0; i < 5; i++)
                Assert.Equal(ru.Contains($"{{{i}}}"), en.Contains($"{{{i}}}"));
    }
}

public class TreeAndTrashTests
{
    [Fact]
    public void TreeDropsTheCommonRootAndNestsFolders()
    {
        var request = new AddRequest(1, false, "x", "/tmp");
        request.Load("Show", [
            new(0, "Show/Season 1/e1.mkv", 10, true),
            new(1, "Show/Season 1/e2.mkv", 10, true),
            new(2, "Show/readme.txt", 1, true),
        ]);
        var rows = request.Tree();
        Assert.Equal(["Season 1", "e1.mkv", "e2.mkv", "readme.txt"], rows.Select(r => r.Name));
        request.SetWanted([0], false);
        Assert.Null(request.CheckState(rows[0].Indices));
        Assert.Equal([0], request.UnwantedIndices);
    }

    [Theory]
    [InlineData("..")]
    [InlineData(".")]
    [InlineData("")]
    public void TrashNeverTargetsTheDownloadFolderOrAbove(string top)
    {
        var folder = Path.GetTempPath();
        Assert.Empty(Trash.Targets(folder, [new(0, top + "/a", 1, true), new(1, top + "/b", 1, true)]));
    }

    [Fact]
    public void TrashNeedsOneCommonRoot() =>
        Assert.Empty(Trash.Targets(Path.GetTempPath(), [new(0, "a/1", 1, true), new(1, "b/2", 1, true)]));
}

public class EngineTests
{
    private static readonly (string, byte[])[] Files =
    [
        ("Сезон 1/серия 1.bin", RandomNumberGenerator.GetBytes(70_000)),
        ("описание.txt", Encoding.UTF8.GetBytes("привет")),
    ];

    private static void Wait(AppModel model, Func<bool> done)
    {
        for (var i = 0; i < 100 && !done(); i++)
        {
            Thread.Sleep(100);
            model.Refresh();
        }
        Assert.True(done(), string.Join("; ", model.Items.Select(x => $"{x.Status} {x.Detail}")));
    }

    [Fact]
    public async Task AddVerifyRestoreAndDeleteWithCyrillicPaths()
    {
        using var temp = new TempFolder();
        var config = Path.Combine(temp.Path, "Настройки", "engine");
        var downloads = Path.Combine(temp.Path, "Загрузки");
        var trash = Directory.CreateDirectory(Path.Combine(temp.Path, "trash")).FullName;
        Directory.CreateDirectory(downloads);
        var torrent = Torrents.Create(Path.Combine(temp.Path, "тест.torrent"), "Раздача", Files, downloads);
        var settings = Settings.Load(Path.Combine(temp.Path, "app.json"));
        settings.DownloadFolder = downloads;
        var platform = new FakePlatform(trash);

        using (var model = new AppModel(new TransmissionEngine(config, downloads), settings, platform, a => a()))
        {
            model.Open([torrent]);
            var request = Assert.Single(model.AddQueue);
            Assert.True(request.HasMetadata);
            Assert.Equal(2, request.Files.Count);
            Assert.Equal("Раздача", request.Name);
            model.Confirm(request);
            // The data is already on disk, so the check ends in seeding.
            Wait(model, () => model.Items is [{ Status: ItemStatus.Seeding }]);
            Assert.StartsWith("magnet:?xt=urn:btih:", model.MagnetLinks([model.Items[0].Id]));
        }

        using (var model = new AppModel(new TransmissionEngine(config, downloads), settings, platform, a => a()))
        {
            Wait(model, () => model.Items is [{ Name: "Раздача" }]);
            model.Remove([model.Items[0].Id], withFiles: true);
            await model.PendingDeletion;
            Assert.Empty(model.Items);
            Assert.False(Directory.Exists(Path.Combine(downloads, "Раздача")));
            Assert.True(File.Exists(Path.Combine(trash, "Раздача", "Сезон 1", "серия 1.bin")));
            Assert.True(Directory.Exists(downloads));
        }
    }

    [Fact]
    public void CancelDuplicateAndBadInput()
    {
        using var temp = new TempFolder();
        var settings = Settings.Load(Path.Combine(temp.Path, "app.json"));
        settings.DownloadFolder = temp.Path;
        var torrent = Torrents.Create(Path.Combine(temp.Path, "a.torrent"), "A", Files, null);
        var bad = Path.Combine(temp.Path, "bad.torrent");
        File.WriteAllText(bad, "not a torrent");

        using var model = new AppModel(new TransmissionEngine(Path.Combine(temp.Path, "engine"), temp.Path), settings,
            new FakePlatform(temp.Path), a => a());
        var alerts = new List<string>();
        model.Alert += alerts.Add;

        model.Open([bad]);
        model.Paste("just text");
        Assert.Equal(2, alerts.Count);

        model.Open([torrent]);
        model.Cancel(model.AddQueue[0]);
        Wait(model, () => model.Items.Count == 0);

        model.Open([torrent]);
        model.Confirm(model.AddQueue[0]);
        model.Open([torrent]);
        Assert.Empty(model.AddQueue);
        Assert.Equal(model.Items[0].Id, model.Highlighted);

        model.Open(["magnet:?xt=urn:btih:0123456789abcdef0123456789abcdef01234567&dn=%D0%A4%D0%B8%D0%BB%D1%8C%D0%BC+1"]);
        var magnet = Assert.Single(model.AddQueue);
        Assert.False(magnet.HasMetadata);
        Assert.Equal("Фильм 1", magnet.Name);
        model.Cancel(magnet);
    }

    [Fact]
    public void SpeedLimitAndSettingsPersist()
    {
        using var temp = new TempFolder();
        var path = Path.Combine(temp.Path, "app.json");
        var settings = Settings.Load(path);
        settings.DownloadFolder = temp.Path;
        using (var model = new AppModel(new TransmissionEngine(Path.Combine(temp.Path, "e"), temp.Path), settings,
                   new FakePlatform(temp.Path), a => a()))
            model.ToggleLimit();
        Assert.True(Settings.Load(path).LimitEnabled);
    }
}

public class SubfolderTests
{
    private static AddRequest Request(params string[] paths)
    {
        var request = new AddRequest(1, false, "name", "base");
        request.Load("name", paths.Select((p, i) => new TorrentFile(i, p, 10, true)).ToList());
        return request;
    }

    [Fact]
    public void SingleFileGetsASubfolderOnlyWhenAsked()
    {
        var request = Request("Setup 2.1.exe");
        Assert.Equal("Setup 2.1", request.SubfolderName);
        Assert.Equal("base", request.Destination);
        request.Subfolder = true;
        Assert.Equal(Path.Combine("base", "Setup 2.1"), request.Destination);
    }

    [Fact]
    public void SeveralFilesAlreadyHaveTheirFolder()
    {
        var request = Request("Game/setup.exe", "Game/data.bin");
        request.Subfolder = true;
        Assert.Null(request.SubfolderName);
        Assert.Equal("Game", request.OwnFolder);
        Assert.Equal("base", request.Destination);
    }
}

public class CategoryTests
{
    private static Category Of(params (string Path, long Size)[] files) =>
        Categories.Of(files.Select((f, i) => new TorrentFile(i, f.Path, f.Size, true)).ToList());

    [Fact]
    public void GuessesWhatATorrentHolds()
    {
        Assert.Equal(Category.Video, Of(("s/01.MKV", 900), ("s/ru.srt", 1), ("s/poster.jpg", 5)));
        Assert.Equal(Category.Programs, Of(("g/setup.exe", 5), ("g/data.bin", 900)));
        Assert.Equal(Category.Programs, Of(("ubuntu.iso", 900)));
        Assert.Equal(Category.Music, Of(("a/01.flac", 300), ("a/cover.jpg", 5), ("a/log.txt", 1)));
        Assert.Equal(Category.Books, Of(("book.epub", 3)));
        Assert.Equal(Category.Other, Of(("data.bin", 10)));
    }
}
