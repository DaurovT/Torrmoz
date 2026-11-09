import Foundation

/// The torrent engine as the app sees it. TransmissionEngine implements it today;
/// the PRD keeps the door open to a libtorrent-based engine behind the same protocol.
public protocol TorrentEngine: AnyObject, Sendable {
    /// Engine events (metadata ready, download finished). Delivered on an engine thread.
    var events: AsyncStream<EngineEvent> { get }

    func addMagnet(_ link: String, downloadDirectory: URL?, paused: Bool) throws -> TorrentID
    func addTorrentFile(at url: URL, downloadDirectory: URL?, paused: Bool) throws -> TorrentID

    func torrents() -> [TorrentSnapshot]
    func snapshot(of id: TorrentID) -> TorrentSnapshot?
    func files(of id: TorrentID) -> [TorrentFile]
    func setFiles(_ indices: [Int], wanted: Bool, in id: TorrentID)
    func magnetLink(of id: TorrentID) -> String?

    /// Changes where the torrent saves data, without moving what is already there.
    func setDownloadDirectory(_ url: URL, for id: TorrentID)
    /// Re-checks data on disk.
    func verify(_ id: TorrentID)
    func start(_ id: TorrentID)
    func stop(_ id: TorrentID)
    /// Removes the torrent. With `deleteData`, its files go to the Trash.
    func remove(_ id: TorrentID, deleteData: Bool) throws

    /// Total speed of the session, bytes per second.
    func totalSpeed() -> (down: Double, up: Double)
    var isSpeedLimited: Bool { get }
    func setSpeedLimit(_ limit: SpeedLimit?)
    func setDefaultDownloadDirectory(_ url: URL)

    /// Saves resume data and stops networking. The engine is unusable afterwards.
    func close()
}

public struct TorrentID: Hashable, Sendable, CustomStringConvertible {
    public let rawValue: Int32
    public init(rawValue: Int32) { self.rawValue = rawValue }
    public var description: String { String(rawValue) }
}

public enum EngineEvent: Sendable, Equatable {
    case metadataReady(TorrentID)
    case completed(TorrentID)
}

public struct SpeedLimit: Sendable, Equatable {
    /// kB/s, 1 kB = 1000 bytes.
    public var downloadKBps: Int
    public var uploadKBps: Int

    public init(downloadKBps: Int, uploadKBps: Int) {
        self.downloadKBps = downloadKBps
        self.uploadKBps = uploadKBps
    }

    /// PRD P6: download up to 1 MB/s, upload up to 250 kB/s.
    public static let standard = SpeedLimit(downloadKBps: 1000, uploadKBps: 250)
}

public enum TorrentStatus: Sendable, Equatable {
    case fetchingMetadata
    case checking
    case queued
    case downloading
    case seeding
    case paused
    /// Downloaded and not seeding.
    case finished
    case error
}

public struct TorrentSnapshot: Sendable, Identifiable, Equatable {
    public let id: TorrentID
    public let name: String
    public let status: TorrentStatus
    /// 0...1, of the wanted files.
    public let progress: Double
    public let metadataProgress: Double
    /// 0...1 while files are being checked.
    public let checkProgress: Double
    public let downloadSpeed: Double // bytes/s
    public let uploadSpeed: Double // bytes/s
    /// nil when unknown (no peers yet, paused, done).
    public let eta: TimeInterval?
    public let sizeWhenDone: UInt64
    public let leftUntilDone: UInt64
    public let totalSize: UInt64
    public let uploadedEver: UInt64
    public let ratio: Double
    public let peersConnected: Int
    public let peersSendingToUs: Int
    /// Raw engine message; the UI turns it into plain words.
    public let errorMessage: String?
    public let addedDate: Date
    public let doneDate: Date?
    public let downloadDirectory: URL

    public var downloadedBytes: UInt64 { sizeWhenDone - min(leftUntilDone, sizeWhenDone) }
    /// File or folder of the torrent on disk.
    public var contentURL: URL { downloadDirectory.appending(path: name) }
}

public struct TorrentFile: Sendable, Identifiable, Equatable {
    public let index: Int
    /// Path inside the torrent, e.g. "Season 1/Episode 01.mkv".
    public let path: String
    public let length: UInt64
    public let downloaded: UInt64
    public let progress: Double
    public let wanted: Bool
    public var id: Int { index }
}

public struct EngineError: LocalizedError, Sendable {
    public let message: String
    public init(_ message: String) { self.message = message }
    public var errorDescription: String? { message }
}
