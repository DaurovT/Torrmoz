namespace TorrMoz.Core;

/// <summary>What a torrent holds, for the optional grouping of the list. In the order the groups are shown.</summary>
public enum Category { Video, Music, Programs, Books, Pictures, Archives, Other }

public static class Categories
{
    private static readonly Dictionary<string, Category> Extensions = new(StringComparer.OrdinalIgnoreCase);

    static Categories()
    {
        void Add(Category category, string list)
        {
            foreach (var ext in list.Split(' ')) Extensions["." + ext] = category;
        }
        Add(Category.Video, "mkv mp4 avi mov m4v webm wmv ts m2ts mpg mpeg vob flv");
        Add(Category.Music, "mp3 flac wav aac m4a ogg opus wma alac ape dsf");
        Add(Category.Programs, "exe msi iso img dmg apk pkg deb rpm appx msix");
        Add(Category.Books, "pdf epub fb2 mobi djvu azw3 doc docx rtf cbr cbz");
        Add(Category.Pictures, "jpg jpeg png gif bmp tif tiff webp heic raw psd");
        Add(Category.Archives, "zip rar 7z tar gz bz2 xz zst");
    }

    /// <summary>
    /// The kind holding most of the bytes. An installer makes it a program even if its data
    /// files are bigger (games), unless the torrent is mostly video.
    /// </summary>
    public static Category Of(IReadOnlyList<TorrentFile> files)
    {
        var bytes = new long[Enum.GetValues<Category>().Length];
        var installer = false;
        foreach (var file in files)
        {
            var ext = Path.GetExtension(file.Path);
            bytes[(int)(Extensions.TryGetValue(ext, out var category) ? category : Category.Other)] += file.Length;
            installer |= ext.Equals(".exe", StringComparison.OrdinalIgnoreCase) || ext.Equals(".msi", StringComparison.OrdinalIgnoreCase);
        }
        var total = bytes.Sum();
        if (bytes[(int)Category.Video] * 2 > total) return Category.Video;
        if (installer) return Category.Programs;
        // Unknown files (game data, subtitles, checksums) don't outvote the ones we know.
        var best = Enumerable.Range(0, (int)Category.Other).MaxBy(i => bytes[i]);
        return bytes[best] > 0 ? (Category)best : Category.Other;
    }

    public static string Title(Category category) => L.T(category switch
    {
        Category.Video => "Видео",
        Category.Music => "Музыка",
        Category.Programs => "Программы и игры",
        Category.Books => "Книги и документы",
        Category.Pictures => "Фото и картинки",
        Category.Archives => "Архивы",
        _ => "Другое",
    });
}
