using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Runtime.Versioning;
using Microsoft.Win32;

namespace TorrMoz.App.System;

/// <summary>Registers magnet: links and .torrent files for the current user (no administrator rights).</summary>
[SupportedOSPlatform("windows")]
public static partial class Associations
{
    public const string AppId = "TorrMoz";
    private const string FileType = "TorrMoz.torrent";
    private const string Classes = @"Software\Classes\";

    private static string Exe => Environment.ProcessPath!;
    private static string Command => $"\"{Exe}\" \"%1\"";

    public static void Register()
    {
        Write(FileType, null, "BitTorrent");
        Write(FileType + @"\DefaultIcon", null, $"\"{Exe}\",0");
        Write(FileType + @"\shell\open\command", null, Command);
        Write(@".torrent\OpenWithProgids", FileType, "");
        // Takes .torrent files only if no program has them yet.
        if (string.IsNullOrEmpty(Read(Classes + ".torrent"))) Write(".torrent", null, FileType);
        WriteProtocol("TorrMoz.magnet");
        // Used by notifications to show a finished download.
        WriteProtocol("torrmoz");
        Write(@"AppUserModelId\" + AppId, "DisplayName", AppId);

        using (var caps = Registry.CurrentUser.CreateSubKey(@"Software\TorrMoz\Capabilities"))
        {
            caps.SetValue("ApplicationName", AppId);
            caps.SetValue("ApplicationDescription", "BitTorrent client");
            using (var files = caps.CreateSubKey("FileAssociations")) files.SetValue(".torrent", FileType);
            using (var urls = caps.CreateSubKey("UrlAssociations")) urls.SetValue("magnet", "TorrMoz.magnet");
        }
        using (var apps = Registry.CurrentUser.CreateSubKey(@"Software\RegisteredApplications"))
            apps.SetValue(AppId, @"Software\TorrMoz\Capabilities");
        SHChangeNotify(0x08000000, 0, 0, 0);
    }

    public static void Unregister()
    {
        foreach (var key in new[] { FileType, "TorrMoz.magnet", "torrmoz", @"AppUserModelId\" + AppId })
            Registry.CurrentUser.DeleteSubKeyTree(Classes + key, throwOnMissingSubKey: false);
        if (Read(Classes + @"magnet\shell\open\command")?.Contains("TorrMoz.exe", StringComparison.OrdinalIgnoreCase) == true)
            Registry.CurrentUser.DeleteSubKeyTree(Classes + "magnet", throwOnMissingSubKey: false);
        Registry.CurrentUser.DeleteSubKeyTree(@"Software\TorrMoz", throwOnMissingSubKey: false);
        using (var type = Registry.CurrentUser.OpenSubKey(Classes + ".torrent", writable: true))
            if (type?.GetValue(null) as string == FileType) type.DeleteValue("", throwOnMissingValue: false);
        using (var with = Registry.CurrentUser.OpenSubKey(Classes + @".torrent\OpenWithProgids", writable: true))
            with?.DeleteValue(FileType, throwOnMissingValue: false);
        using var apps = Registry.CurrentUser.OpenSubKey(@"Software\RegisteredApplications", writable: true);
        apps?.DeleteValue(AppId, throwOnMissingValue: false);
    }

    private static string? Choice(string key)
    {
        using var k = Registry.CurrentUser.OpenSubKey(key + @"\UserChoice");
        return k?.GetValue("ProgId") as string;
    }

    public static bool IsDefaultForMagnet =>
        Choice(@"Software\Microsoft\Windows\Shell\Associations\UrlAssociations\magnet") is { } choice
            ? choice == "TorrMoz.magnet"
            : Read(Classes + @"magnet\shell\open\command") == Command;

    public static bool IsDefaultForFiles =>
        Choice(@"Software\Microsoft\Windows\CurrentVersion\Explorer\FileExts\.torrent") is { } choice
            ? choice == FileType
            : Read(Classes + ".torrent") == FileType;

    /// <summary>Takes magnet links and .torrent files. If another app was chosen before, Windows only lets the user change it.</summary>
    public static void MakeDefault()
    {
        Register();
        WriteProtocol("magnet");
        Write(".torrent", null, FileType);
        SHChangeNotify(0x08000000, 0, 0, 0);
        if (!IsDefaultForMagnet || !IsDefaultForFiles)
            Process.Start(new ProcessStartInfo("ms-settings:defaultapps?registeredAppUser=" + AppId) { UseShellExecute = true });
    }

    private static void WriteProtocol(string scheme)
    {
        Write(scheme, null, "URL:" + scheme);
        Write(scheme, "URL Protocol", "");
        Write(scheme + @"\DefaultIcon", null, $"\"{Exe}\",0");
        Write(scheme + @"\shell\open\command", null, Command);
    }

    private static void Write(string key, string? name, string value)
    {
        using var k = Registry.CurrentUser.CreateSubKey(Classes + key);
        k.SetValue(name, value);
    }

    private static string? Read(string key)
    {
        using var k = Registry.CurrentUser.OpenSubKey(key);
        return k?.GetValue(null) as string;
    }

    [LibraryImport("shell32.dll")]
    private static partial void SHChangeNotify(int eventId, uint flags, nint item1, nint item2);
}
