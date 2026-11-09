import CTorrentEngine
import Foundation

/// TorrentEngine backed by libtransmission through the C bridge.
/// libtransmission is thread-safe; the lock here only guards opening/closing the session.
public final class TransmissionEngine: TorrentEngine, @unchecked Sendable {
    public let events: AsyncStream<EngineEvent>

    private let lock = NSLock()
    private var handle: OpaquePointer?
    private let sink: EventSink

    /// - Parameters:
    ///   - configDirectory: where resume files and engine settings live (Application Support).
    ///   - downloadDirectory: default folder for new torrents.
    ///   - restoreTorrents: load torrents saved by the previous run.
    public init(configDirectory: URL, downloadDirectory: URL, restoreTorrents: Bool = true) throws {
        guard let session = te_session_open(configDirectory.path, downloadDirectory.path) else {
            throw EngineError("Could not start the torrent engine in \(configDirectory.path)")
        }
        let (stream, continuation) = AsyncStream<EngineEvent>.makeStream(bufferingPolicy: .unbounded)
        events = stream
        sink = EventSink(continuation: continuation)
        handle = session

        te_session_set_event_callback(session, { id, event, context in
            guard let context else { return }
            let sink = Unmanaged<EventSink>.fromOpaque(context).takeUnretainedValue()
            let torrent = TorrentID(rawValue: id)
            switch event {
            case Int32(TE_EVENT_METADATA_READY.rawValue): sink.continuation.yield(.metadataReady(torrent))
            case Int32(TE_EVENT_COMPLETED.rawValue): sink.continuation.yield(.completed(torrent))
            default: break
            }
        }, Unmanaged.passUnretained(sink).toOpaque())

        if restoreTorrents {
            te_session_load_torrents(session)
        }
    }

    deinit {
        close()
    }

    public func close() {
        lock.lock()
        defer { lock.unlock() }
        guard let session = handle else { return }
        handle = nil
        te_session_set_event_callback(session, nil, nil)
        te_session_close(session)
        sink.continuation.finish()
    }

    // MARK: Adding

    public func addMagnet(_ link: String, downloadDirectory: URL?, paused: Bool) throws -> TorrentID {
        try add(into: downloadDirectory) { session, dir, error in te_add_magnet(session, link, dir, paused, error) }
    }

    public func addTorrentFile(at url: URL, downloadDirectory: URL?, paused: Bool) throws -> TorrentID {
        try add(into: downloadDirectory) { session, dir, error in te_add_torrent_file(session, url.path, dir, paused, error) }
    }

    private func add(
        into directory: URL?,
        _ call: (OpaquePointer, UnsafePointer<CChar>?, UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>) -> Int32
    ) throws -> TorrentID {
        try withSession { session in
            var error: UnsafeMutablePointer<CChar>?
            let id = withOptionalCString(directory?.path) { dir in call(session, dir, &error) }
            guard id > 0 else {
                throw EngineError(takeString(error) ?? "The torrent could not be added")
            }
            return TorrentID(rawValue: id)
        }
    }

    // MARK: Reading

    public func torrents() -> [TorrentSnapshot] {
        (try? withSession { session in
            let count = te_torrent_ids(session, nil, 0)
            guard count > 0 else { return [] }
            var ids = [Int32](repeating: 0, count: count)
            let total = te_torrent_ids(session, &ids, count)
            return ids.prefix(min(total, count)).compactMap { snapshot(session, $0) }
        }) ?? []
    }

    public func snapshot(of id: TorrentID) -> TorrentSnapshot? {
        try? withSession { session in snapshot(session, id.rawValue) }
    }

    public func files(of id: TorrentID) -> [TorrentFile] {
        (try? withSession { session in
            let count = te_torrent_file_count(session, id.rawValue)
            return (0..<count).compactMap { index -> TorrentFile? in
                var file = te_file()
                var name: UnsafeMutablePointer<CChar>?
                guard te_torrent_file(session, id.rawValue, index, &file, &name) else { return nil }
                return TorrentFile(
                    index: index,
                    path: takeString(name) ?? "",
                    length: file.length,
                    downloaded: file.have,
                    progress: file.progress,
                    wanted: file.wanted
                )
            }
        }) ?? []
    }

    public func magnetLink(of id: TorrentID) -> String? {
        try? withSession { session in takeString(te_torrent_magnet(session, id.rawValue)) }
    }

    public func totalSpeed() -> (down: Double, up: Double) {
        (try? withSession { session in
            var down = 0.0
            var up = 0.0
            te_session_speed(session, &down, &up)
            return (down, up)
        }) ?? (0, 0)
    }

    public var isSpeedLimited: Bool {
        (try? withSession { session in te_session_is_speed_limited(session) }) ?? false
    }

    // MARK: Changing

    public func setFiles(_ indices: [Int], wanted: Bool, in id: TorrentID) {
        let raw = indices.compactMap { UInt32(exactly: $0) }
        guard !raw.isEmpty else { return }
        try? withSession { session in te_torrent_set_files_wanted(session, id.rawValue, raw, raw.count, wanted) }
    }

    public func setDownloadDirectory(_ url: URL, for id: TorrentID) {
        try? withSession { session in te_torrent_set_download_dir(session, id.rawValue, url.path) }
    }

    public func verify(_ id: TorrentID) {
        try? withSession { session in te_torrent_verify(session, id.rawValue) }
    }

    public func start(_ id: TorrentID) {
        try? withSession { session in te_torrent_start(session, id.rawValue) }
    }

    public func stop(_ id: TorrentID) {
        try? withSession { session in te_torrent_stop(session, id.rawValue) }
    }

    public func remove(_ id: TorrentID, deleteData: Bool) throws {
        let content = deleteData ? snapshot(of: id).flatMap(Self.trashableContent) : nil
        try withSession { session in te_torrent_remove(session, id.rawValue) }
        if let content, FileManager.default.fileExists(atPath: content.path) {
            try FileManager.default.trashItem(at: content, resultingItemURL: nil)
        }
    }

    public func setSpeedLimit(_ limit: SpeedLimit?) {
        try? withSession { session in
            te_session_set_speed_limit(
                session,
                limit != nil,
                UInt32(clamping: limit?.downloadKBps ?? 0),
                UInt32(clamping: limit?.uploadKBps ?? 0)
            )
        }
    }

    public func setDefaultDownloadDirectory(_ url: URL) {
        try? withSession { session in te_session_set_download_dir(session, url.path) }
    }

    // MARK: Helpers

    private func withSession<T>(_ body: (OpaquePointer) throws -> T) throws -> T {
        lock.lock()
        defer { lock.unlock() }
        guard let session = handle else { throw EngineError("The torrent engine is closed") }
        return try body(session)
    }

    private func snapshot(_ session: OpaquePointer, _ id: Int32) -> TorrentSnapshot? {
        var stat = te_stat()
        guard te_torrent_stat(session, id, &stat) else { return nil }
        let errorText = stat.error_kind != Int32(TE_ERROR_NONE.rawValue)
            ? takeString(te_torrent_error_string(session, id)).flatMap { $0.isEmpty ? nil : $0 }
            : nil
        return TorrentSnapshot(
            id: TorrentID(rawValue: id),
            name: takeString(te_torrent_name(session, id)) ?? "",
            status: Self.status(of: stat),
            progress: Double(stat.percent_done),
            metadataProgress: Double(stat.metadata_progress),
            checkProgress: Double(stat.recheck_progress),
            downloadSpeed: stat.down_bytes_per_sec,
            uploadSpeed: stat.up_bytes_per_sec,
            eta: stat.eta_seconds >= 0 ? TimeInterval(stat.eta_seconds) : nil,
            sizeWhenDone: stat.size_when_done,
            leftUntilDone: stat.left_until_done,
            totalSize: stat.total_size,
            uploadedEver: stat.uploaded_ever,
            ratio: Double(stat.ratio),
            peersConnected: Int(stat.peers_connected),
            peersSendingToUs: Int(stat.peers_sending_to_us),
            errorMessage: errorText,
            addedDate: Date(timeIntervalSince1970: TimeInterval(stat.added_date)),
            doneDate: stat.done_date > 0 ? Date(timeIntervalSince1970: TimeInterval(stat.done_date)) : nil,
            downloadDirectory: URL(fileURLWithPath: takeString(te_torrent_download_dir(session, id)) ?? "", isDirectory: true)
        )
    }

    static func status(of stat: te_stat) -> TorrentStatus {
        // Tracker errors are only warnings: DHT and PEX usually keep the download going.
        if stat.error_kind == Int32(TE_ERROR_LOCAL.rawValue) { return .error }
        switch stat.activity {
        case Int32(TE_ACTIVITY_STOPPED.rawValue):
            return stat.has_metadata && stat.percent_done >= 1 ? .finished : .paused
        case Int32(TE_ACTIVITY_CHECK_WAIT.rawValue), Int32(TE_ACTIVITY_CHECK.rawValue):
            return .checking
        case Int32(TE_ACTIVITY_DOWNLOAD_WAIT.rawValue), Int32(TE_ACTIVITY_SEED_WAIT.rawValue):
            return .queued
        case Int32(TE_ACTIVITY_SEED.rawValue):
            return .seeding
        default:
            return stat.has_metadata ? .downloading : .fetchingMetadata
        }
    }

    /// The torrent's own file or folder, never the download folder itself.
    private static func trashableContent(_ torrent: TorrentSnapshot) -> URL? {
        let name = torrent.name
        guard torrent.metadataProgress >= 1, !name.isEmpty, name != ".", name != "..",
              !name.contains("/") else { return nil }
        let content = torrent.contentURL.standardizedFileURL
        let folder = torrent.downloadDirectory.standardizedFileURL
        guard content.deletingLastPathComponent() == folder else { return nil }
        return content
    }
}

private final class EventSink: @unchecked Sendable {
    let continuation: AsyncStream<EngineEvent>.Continuation
    init(continuation: AsyncStream<EngineEvent>.Continuation) { self.continuation = continuation }
}

/// Converts a malloc'ed C string from the bridge to String and frees it.
private func takeString(_ pointer: UnsafeMutablePointer<CChar>?) -> String? {
    guard let pointer else { return nil }
    defer { te_free(pointer) }
    return String(cString: pointer)
}

private func withOptionalCString<T>(_ string: String?, _ body: (UnsafePointer<CChar>?) throws -> T) rethrows -> T {
    guard let string else { return try body(nil) }
    return try string.withCString { try body($0) }
}
