using System.Diagnostics;
using System.Runtime.InteropServices;
using TorrMoz.Core;

namespace TorrMoz.App.System;

/// <summary>Windows services. Elsewhere (development on macOS) only the trash works.</summary>
public sealed partial class DesktopPlatform : IPlatform
{
    private bool _awake;

    public void MoveToTrash(string path)
    {
        if (OperatingSystem.IsWindows())
        {
            Recycle(path);
            return;
        }
        var trash = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), ".Trash",
            $"{Path.GetFileName(path)} {DateTime.Now:HH.mm.ss}");
        if (Directory.Exists(path)) Directory.Move(path, trash);
        else File.Move(path, trash);
    }

    /// <summary>Must be called from the same thread every time (the UI thread).</summary>
    public void SetKeepAwake(bool keepAwake)
    {
        if (!OperatingSystem.IsWindows() || keepAwake == _awake) return;
        _awake = keepAwake;
        const uint continuous = 0x80000000, systemRequired = 0x00000001;
        // Only idle system sleep is blocked; the screen still turns off as usual.
        SetThreadExecutionState(keepAwake ? continuous | systemRequired : continuous);
    }

    public void Notify(string title, string body, string? revealPath)
    {
#if WINDOWS
        try
        {
            static string Escape(string s) => global::System.Security.SecurityElement.Escape(s) ?? "";
            var launch = revealPath is null ? "torrmoz:open" : "torrmoz:reveal?" + Uri.EscapeDataString(revealPath);
            var xml = new global::Windows.Data.Xml.Dom.XmlDocument();
            xml.LoadXml($"<toast activationType=\"protocol\" launch=\"{Escape(launch)}\"><visual><binding template=\"ToastGeneric\">" +
                        $"<text>{Escape(title)}</text><text>{Escape(body)}</text></binding></visual></toast>");
            global::Windows.UI.Notifications.ToastNotificationManager.CreateToastNotifier(Associations.AppId)
                .Show(new global::Windows.UI.Notifications.ToastNotification(xml));
        }
        catch (Exception e) when (e is COMException or UnauthorizedAccessException)
        {
            // Notifications can be turned off by policy; downloads carry on.
        }
#endif
    }

    public static void Reveal(string path)
    {
        var exists = File.Exists(path) || Directory.Exists(path);
        var folder = exists ? path : Path.GetDirectoryName(path);
        if (folder is null || !(exists || Directory.Exists(folder))) return;
        if (OperatingSystem.IsWindows())
            Process.Start("explorer.exe", exists ? $"/select,\"{path}\"" : $"\"{folder}\"");
        else
            Process.Start("open", exists ? ["-R", path] : [folder]);
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct FileOperation
    {
        public nint Window;
        public uint Function;
        public nint From;
        public nint To;
        public ushort Flags;
        public int Aborted;
        public nint NameMappings;
        public nint ProgressTitle;
    }

    private static void Recycle(string path)
    {
        const ushort silent = 0x0004, noConfirmation = 0x0010, allowUndo = 0x0040, noErrorUi = 0x0400, warnBeforeNuke = 0x4000;
        // The path list ends with two NULs.
        var from = Marshal.StringToHGlobalUni(path + "\0");
        try
        {
            var operation = new FileOperation
            {
                Function = 3, // FO_DELETE
                From = from,
                Flags = silent | noConfirmation | allowUndo | noErrorUi | warnBeforeNuke,
            };
            var result = SHFileOperation(ref operation);
            if (result != 0 || operation.Aborted != 0)
                throw new IOException($"Could not recycle {path} (error {result})");
        }
        finally
        {
            Marshal.FreeHGlobal(from);
        }
    }

    [DllImport("shell32.dll", EntryPoint = "SHFileOperationW")]
    private static extern int SHFileOperation(ref FileOperation operation);

    [LibraryImport("kernel32.dll")]
    private static partial uint SetThreadExecutionState(uint flags);
}
