using System.Runtime.InteropServices;

namespace TorrMoz.Core;

/// <summary>P/Invoke declarations for engine_bridge.h.</summary>
internal static unsafe partial class Native
{
    private const string Lib = "torrmoz_engine";

    [StructLayout(LayoutKind.Sequential)]
    public struct Stat
    {
        public int Id;
        public int Activity;
        public int ErrorKind;
        public byte HasMetadata;
        public float MetadataProgress;
        public float PercentDone;
        public float RecheckProgress;
        public float Ratio;
        public double DownBytesPerSec;
        public double UpBytesPerSec;
        public long EtaSeconds;
        public ulong SizeWhenDone;
        public ulong LeftUntilDone;
        public ulong TotalSize;
        public ulong UploadedEver;
        public uint PeersConnected;
        public uint PeersSendingToUs;
        public long AddedDate;
        public long DoneDate;
    }

    [StructLayout(LayoutKind.Sequential)]
    public struct FileInfo
    {
        public ulong Length;
        public ulong Have;
        public double Progress;
        public byte Wanted;
    }

    [LibraryImport(Lib, StringMarshalling = StringMarshalling.Utf8)]
    public static partial nint te_session_open(string configDir, string downloadDir);
    [LibraryImport(Lib)] public static partial void te_session_close(nint session);
    [LibraryImport(Lib)]
    public static partial void te_session_set_event_callback(nint session, delegate* unmanaged<int, int, nint, void> callback, nint context);
    [LibraryImport(Lib)] public static partial nuint te_session_load_torrents(nint session);
    [LibraryImport(Lib)]
    public static partial void te_session_set_speed_limit(nint session, byte enabled, uint downKbps, uint upKbps);
    [LibraryImport(Lib, StringMarshalling = StringMarshalling.Utf8)]
    public static partial void te_session_set_download_dir(nint session, string directory);

    [LibraryImport(Lib, StringMarshalling = StringMarshalling.Utf8)]
    public static partial int te_add_magnet(nint session, string magnet, string? downloadDir, byte paused, out nint error);
    [LibraryImport(Lib, StringMarshalling = StringMarshalling.Utf8)]
    public static partial int te_add_torrent_file(nint session, string path, string? downloadDir, byte paused, out nint error);

    [LibraryImport(Lib)] public static partial nuint te_torrent_ids(nint session, int* output, nuint capacity);
    [LibraryImport(Lib)] public static partial byte te_torrent_stat(nint session, int id, out Stat stat);
    [LibraryImport(Lib)] public static partial nint te_torrent_name(nint session, int id);
    [LibraryImport(Lib)] public static partial nint te_torrent_error_string(nint session, int id);
    [LibraryImport(Lib)] public static partial nint te_torrent_magnet(nint session, int id);
    [LibraryImport(Lib)] public static partial nint te_torrent_download_dir(nint session, int id);
    [LibraryImport(Lib)] public static partial nuint te_torrent_file_count(nint session, int id);
    [LibraryImport(Lib)] public static partial byte te_torrent_file(nint session, int id, nuint index, out FileInfo file, out nint name);
    [LibraryImport(Lib)]
    public static partial void te_torrent_set_files_wanted(nint session, int id, uint* indices, nuint count, byte wanted);
    [LibraryImport(Lib, StringMarshalling = StringMarshalling.Utf8)]
    public static partial void te_torrent_set_download_dir(nint session, int id, string directory);
    [LibraryImport(Lib)] public static partial void te_torrent_verify(nint session, int id);
    [LibraryImport(Lib)] public static partial void te_torrent_start(nint session, int id);
    [LibraryImport(Lib)] public static partial void te_torrent_stop(nint session, int id);
    [LibraryImport(Lib)] public static partial void te_torrent_remove(nint session, int id);
    [LibraryImport(Lib)] public static partial void te_free(nint pointer);

    /// <summary>Converts a malloc'ed UTF-8 string from the bridge and frees it.</summary>
    public static string? Take(nint pointer)
    {
        if (pointer == 0) return null;
        try { return Marshal.PtrToStringUTF8(pointer); }
        finally { te_free(pointer); }
    }
}
