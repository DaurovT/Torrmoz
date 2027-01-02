namespace TorrMoz.Core;

public enum ItemStatus { Metadata, Checking, Downloading, Paused, Seeding, Done, Error }
public enum ItemKind { Disc, Video, Archive }
public enum PrimaryAction { Pause, Resume, Retry }

/// <summary>What a row shows. Built from an engine snapshot once a second.</summary>
public sealed record TorrentItem
{
    public required int Id { get; init; }
    public required string Name { get; init; }
    public ItemKind Kind { get; init; }
    public Category Category { get; init; } = Category.Other;
    public ItemStatus Status { get; init; }
    public double Ring { get; init; }
    public string Label { get; init; } = "";
    public string Detail { get; init; } = "";
    public PrimaryAction Action { get; init; }
    public double DownloadSpeed { get; init; }
    public double UploadSpeed { get; init; }
    public string ContentPath { get; init; } = "";
    public string DownloadDirectory { get; init; } = "";
    public long SizeWhenDone { get; init; }
    public long LeftUntilDone { get; init; }
    /// <summary>An error that a re-check of the data can fix.</summary>
    public bool NeedsVerify { get; init; }

    public bool IsComplete => Status is ItemStatus.Seeding or ItemStatus.Done;
    public bool IsRunning => Status is ItemStatus.Downloading or ItemStatus.Seeding or ItemStatus.Metadata or ItemStatus.Checking;

    public static TorrentItem From(TorrentSnapshot t, ItemKind? kindHint = null)
    {
        var got = Format.Size(t.DownloadedBytes);
        var total = Format.Size(t.SizeWhenDone);
        const string sep = "  ·  ";
        var hasMetadata = t.MetadataProgress >= 1;

        ItemStatus status;
        double ring;
        string label, detail;
        var action = PrimaryAction.Pause;

        switch (t.Status)
        {
            case TorrentStatus.Error:
                (status, ring, label, detail, action) =
                    (ItemStatus.Error, 1, L.T("Ошибка"), ErrorText.Describe(t), PrimaryAction.Retry);
                break;
            case TorrentStatus.FetchingMetadata:
                (status, ring, label) = (ItemStatus.Metadata, 0.25, L.T("Метаданные…"));
                detail = L.T("Размер пока неизвестен") + sep + Plural.Peers(t.PeersConnected);
                break;
            case TorrentStatus.Checking:
                (status, ring) = (ItemStatus.Checking, t.CheckProgress);
                label = L.T("Проверка {0}", Format.Percent(t.CheckProgress));
                detail = L.T("Проверено {0} из {1}", Format.Size(t.SizeWhenDone * t.CheckProgress), total);
                break;
            case TorrentStatus.Downloading or TorrentStatus.Queued:
                (status, ring, label) = (ItemStatus.Downloading, t.Progress, Format.Percent(t.Progress));
                detail = L.T("{0} из {1}", got, total);
                if (t.PeersConnected == 0 && t.DownloadSpeed < 1)
                {
                    detail += sep + L.T("Ищем участников…");
                }
                else
                {
                    detail += sep + "↓ " + Format.Speed(t.DownloadSpeed);
                    if (t.Eta is { } eta) detail += sep + L.T("осталось {0}", Format.Duration(eta));
                }
                break;
            case TorrentStatus.Seeding:
                (status, ring, label) = (ItemStatus.Seeding, 1, L.T("Раздача"));
                detail = total + sep + L.T("раздаётся") + sep + "↑ " + Format.Speed(t.UploadSpeed);
                break;
            default:
                action = PrimaryAction.Resume;
                if (t.Status == TorrentStatus.Finished || (t.Progress >= 1 && hasMetadata))
                {
                    (status, ring, label) = (ItemStatus.Done, 1, L.T("Готово"));
                    detail = total + sep + L.T("рейтинг {0}", Format.Ratio(t.Ratio));
                }
                else
                {
                    (status, ring, label) = (ItemStatus.Paused, t.Progress, L.T("Пауза"));
                    detail = (hasMetadata ? L.T("{0} из {1}", got, total) : L.T("Размер пока неизвестен")) + sep + L.T("на паузе");
                }
                break;
        }

        return new TorrentItem
        {
            Id = t.Id,
            Name = t.Name,
            Kind = kindHint ?? KindOf(t.Name),
            Status = status,
            Ring = ring,
            Label = label,
            Detail = detail,
            Action = action,
            DownloadSpeed = t.DownloadSpeed,
            UploadSpeed = t.UploadSpeed,
            ContentPath = t.ContentPath,
            DownloadDirectory = t.DownloadDirectory,
            SizeWhenDone = t.SizeWhenDone,
            LeftUntilDone = t.LeftUntilDone,
            NeedsVerify = (t.ErrorMessage ?? "").Contains("No data found", StringComparison.OrdinalIgnoreCase),
        };
    }

    public static ItemKind KindOf(string name)
    {
        var ext = Path.GetExtension(name).TrimStart('.').ToLowerInvariant();
        if (ext is "iso" or "dmg" or "img" or "msi") return ItemKind.Disc;
        if (ext is "mkv" or "mp4" or "avi" or "mov" or "m4v" or "webm" or "wmv" or "ts") return ItemKind.Video;
        var lower = name.ToLowerInvariant();
        return new[] { "1080p", "2160p", "720p", "4k", "bdrip", "webrip", "hdtv" }.Any(lower.Contains)
            ? ItemKind.Video
            : ItemKind.Archive;
    }
}

/// <summary>Turns engine errors into plain words.</summary>
public static class ErrorText
{
    public static string Describe(TorrentSnapshot t)
    {
        var folder = t.DownloadDirectory;
        var message = t.ErrorMessage ?? "";
        var folderName = Path.GetFileName(Path.TrimEndingDirectorySeparator(folder));
        if (folderName.Length == 0) folderName = folder;

        if (!Directory.Exists(folder))
        {
            var root = Path.GetPathRoot(folder);
            if (!string.IsNullOrEmpty(root) && !Directory.Exists(root))
                return L.T("Папка недоступна — внешний диск отключён");
            return L.T("Папка «{0}» не найдена", folderName);
        }
        if (message.Contains("No data found", StringComparison.OrdinalIgnoreCase))
            return L.T("Часть файлов изменилась — докачаем заново");

        // Windows words its system errors in the user's language, so disk space
        // is also checked directly instead of relying on the message alone.
        var free = FreeSpace(folder);
        if (message.Contains("No space", StringComparison.OrdinalIgnoreCase) || (free is { } f && f < t.LeftUntilDone && f < 50_000_000))
        {
            var need = t.LeftUntilDone - (free ?? 0);
            return need > 0 ? L.T("Не хватает места — нужно ещё {0}", Format.Size(need)) : L.T("Не хватает места на диске");
        }
        if (new[] { "Permission denied", "Access is denied", "Отказано в доступе", "Read-only" }
            .Any(s => message.Contains(s, StringComparison.OrdinalIgnoreCase)))
            return L.T("Нет доступа к папке «{0}»", folderName);

        return message.Length == 0 ? L.T("Загрузка остановилась") : L.T("Загрузка остановилась: {0}", message);
    }

    public static long? FreeSpace(string folder)
    {
        try
        {
            var full = Path.GetFullPath(folder);
            // Windows: the drive letter. Elsewhere: the folder itself.
            var root = OperatingSystem.IsWindows() ? Path.GetPathRoot(full)! : full;
            return new DriveInfo(root).AvailableFreeSpace;
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException or ArgumentException)
        {
            return null; // network paths and unplugged drives
        }
    }
}
