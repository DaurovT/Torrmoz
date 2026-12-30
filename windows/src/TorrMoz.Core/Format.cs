namespace TorrMoz.Core;

/// <summary>Sizes, speeds and times the way the design shows them. Units are decimal.</summary>
public static class Format
{
    private static readonly string[] Units = ["Б", "КБ", "МБ", "ГБ", "ТБ"];

    public static (string Number, string Unit) SizeParts(double bytes)
    {
        var value = Math.Max(bytes, 0);
        var index = 0;
        while (value >= 1000 && index < Units.Length - 1)
        {
            value /= 1000;
            index++;
        }
        // Bytes and kilobytes as whole numbers; bigger units keep one decimal below 100.
        var number = index <= 1 || value >= 100
            ? Math.Round(value, MidpointRounding.AwayFromZero).ToString("0", L.Culture)
            : value.ToString("0.0", L.Culture);
        return (number, L.T(Units[index]));
    }

    public static string Size(double bytes)
    {
        var (number, unit) = SizeParts(bytes);
        return $"{number} {unit}";
    }

    public static (string Number, string Unit) SpeedParts(double bytesPerSecond)
    {
        var parts = SizeParts(bytesPerSecond is > 0 and < 1000 ? 1000 : bytesPerSecond);
        var unit = parts.Unit == L.T("Б") ? L.T("КБ") : parts.Unit;
        return (bytesPerSecond <= 0 ? "0" : parts.Number, L.T("{0}/с", unit));
    }

    public static string Speed(double bytesPerSecond)
    {
        var (number, unit) = SpeedParts(bytesPerSecond);
        return $"{number} {unit}";
    }

    public static string Limit(int kilobytesPerSecond) =>
        kilobytesPerSecond >= 1000 && kilobytesPerSecond % 1000 == 0
            ? $"{kilobytesPerSecond / 1000} {L.T("МБ/с")}"
            : Speed(kilobytesPerSecond * 1000.0);

    public static string Duration(double seconds)
    {
        var minutes = (long)Math.Ceiling(seconds / 60);
        if (minutes < 1) return L.T("меньше минуты");
        if (minutes < 60) return L.T("{0} мин", minutes);
        var hours = minutes / 60;
        var rest = minutes % 60;
        if (hours >= 48) return L.T("{0} дн", hours / 24);
        return rest == 0 ? L.T("{0} ч", hours) : L.T("{0} ч {1} мин", hours, rest);
    }

    public static string Percent(double fraction)
    {
        var value = Math.Clamp(fraction, 0, 1) * 100;
        // 99.9% must not round up to 100 while the download is still running.
        return $"{(int)Math.Floor(value)}%";
    }

    public static string Ratio(double value) => value < 0 ? "—" : value.ToString("0.0", L.Culture);
}

public static class Plural
{
    public static string Russian(int n, string one, string few, string many)
    {
        int mod10 = n % 10, mod100 = n % 100;
        if (mod10 == 1 && mod100 != 11) return one;
        return mod10 is >= 2 and <= 4 && mod100 is < 12 or > 14 ? few : many;
    }

    private static string Count(int n, string one, string few, string many, string en, string ens) =>
        L.IsRussian ? $"{n} {Russian(n, one, few, many)}" : $"{n} {(n == 1 ? en : ens)}";

    public static string Torrents(int n) => Count(n, "торрент", "торрента", "торрентов", "torrent", "torrents");
    public static string Files(int n) => Count(n, "файл", "файла", "файлов", "file", "files");
    public static string Folders(int n) => Count(n, "папка", "папки", "папок", "folder", "folders");

    public static string Downloading(int n) =>
        L.IsRussian ? $"{n} {Russian(n, "загружается", "загружаются", "загружаются")}" : $"{n} downloading";

    public static string Peers(int n) => L.IsRussian
        ? (n == 1 ? "найден 1 пир" : $"{(Russian(n, "найден", "найдено", "найдено"))} {n} {Russian(n, "пир", "пира", "пиров")}")
        : (n == 1 ? "1 peer found" : $"{n} peers found");
}
