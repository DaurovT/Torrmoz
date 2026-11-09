// Stage 0 check: download a torrent from the terminal through TorrentEngine.
//
//   swift run torrmoz-cli "magnet:?xt=urn:btih:..."  [--dir ~/Downloads] [--limit] [--seed]
//   swift run torrmoz-cli path/to/file.torrent
//
// Prints progress once a second. Exits when the download finishes (or keeps seeding
// with --seed). Ctrl+C stops cleanly and saves resume data.

import Dispatch
import Foundation
import TorrentEngine

struct Options {
    var source: String
    var downloadDirectory: URL
    var limit = false
    var seed = false
}

func parseOptions() -> Options? {
    var args = Array(CommandLine.arguments.dropFirst())
    var dir = FileManager.default.homeDirectoryForCurrentUser.appending(path: "Downloads")
    var limit = false
    var seed = false
    var source: String?
    while !args.isEmpty {
        let arg = args.removeFirst()
        switch arg {
        case "--dir":
            guard !args.isEmpty else { return nil }
            dir = URL(fileURLWithPath: (args.removeFirst() as NSString).expandingTildeInPath, isDirectory: true)
        case "--limit": limit = true
        case "--seed": seed = true
        default: source = arg
        }
    }
    guard let source else { return nil }
    return Options(source: source, downloadDirectory: dir, limit: limit, seed: seed)
}

func format(bytes: Double) -> String {
    let formatter = ByteCountFormatter()
    formatter.countStyle = .file
    formatter.allowsNonnumericFormatting = false // "0 KB", not "Zero KB"
    return formatter.string(fromByteCount: Int64(bytes))
}

func format(eta: TimeInterval?) -> String {
    guard let eta else { return "—" }
    let formatter = DateComponentsFormatter()
    formatter.unitsStyle = .abbreviated
    formatter.allowedUnits = eta >= 3600 ? [.hour, .minute] : [.minute, .second]
    return formatter.string(from: eta) ?? "—"
}

func label(_ status: TorrentStatus) -> String {
    switch status {
    case .fetchingMetadata: "metadata"
    case .checking: "checking"
    case .queued: "queued"
    case .downloading: "downloading"
    case .seeding: "seeding"
    case .paused: "paused"
    case .finished: "finished"
    case .error: "ERROR"
    }
}

@MainActor
final class CLI {
    let engine: TorrentEngine
    let options: Options
    var torrent: TorrentID?
    var finished = false

    init(engine: TorrentEngine, options: Options) {
        self.engine = engine
        self.options = options
    }

    func start() throws {
        engine.setSpeedLimit(options.limit ? .standard : nil)
        let id: TorrentID
        if options.source.hasPrefix("magnet:") {
            id = try engine.addMagnet(options.source, downloadDirectory: options.downloadDirectory, paused: false)
        } else {
            let url = URL(fileURLWithPath: (options.source as NSString).expandingTildeInPath)
            id = try engine.addTorrentFile(at: url, downloadDirectory: options.downloadDirectory, paused: false)
        }
        torrent = id
        engine.start(id)
        print("Added torrent #\(id) → \(options.downloadDirectory.path)")
        if options.limit { print("Speed limit on: 1 MB/s down, 250 kB/s up") }
    }

    func handle(_ event: EngineEvent) {
        switch event {
        case .metadataReady(let id) where id == torrent:
            let files = engine.files(of: id)
            print("\nGot the file list: \(files.count) file(s)")
            for file in files.prefix(10) {
                print("  • \(file.path)  (\(format(bytes: Double(file.length))))")
            }
            if files.count > 10 { print("  … and \(files.count - 10) more") }
        case .completed(let id) where id == torrent:
            finished = true
            if let snap = engine.snapshot(of: id) {
                print("\nDone: \(snap.contentURL.path)")
            }
            if !options.seed { stop(code: 0) }
        default:
            break
        }
    }

    func tick() {
        guard let id = torrent, let snap = engine.snapshot(of: id) else { return }
        let total = engine.totalSpeed()
        var line = String(format: "%5.1f%%", snap.progress * 100)
        line += "  \(label(snap.status))"
        line += "  ↓ \(format(bytes: total.down))/s  ↑ \(format(bytes: total.up))/s"
        line += "  peers \(snap.peersSendingToUs)/\(snap.peersConnected)"
        if snap.status == .fetchingMetadata {
            line += "  metadata \(Int(snap.metadataProgress * 100))%"
        } else {
            line += "  \(format(bytes: Double(snap.downloadedBytes))) of \(format(bytes: Double(snap.sizeWhenDone)))"
            line += "  eta \(format(eta: snap.eta))"
        }
        if let error = snap.errorMessage { line += "  [\(error)]" }
        print(line)
        if !finished, snap.progress >= 1, snap.status != .fetchingMetadata, !options.seed {
            finished = true
            print("\nDone: \(snap.contentURL.path)")
            stop(code: 0)
        }
    }

    func stop(code: Int32) {
        print("Saving resume data and closing…")
        engine.close()
        exit(code)
    }
}

setvbuf(stdout, nil, _IOLBF, 0) // print line by line even when piped to a file

guard let options = parseOptions() else {
    print("Usage: torrmoz-cli <magnet-link | file.torrent> [--dir PATH] [--limit] [--seed]")
    exit(2)
}

let configDirectory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    .appending(path: "TorrMoz CLI", directoryHint: .isDirectory)

let cli: CLI
do {
    // Resume data of earlier runs is not restored: the CLI works with one torrent at a time.
    let engine = try TransmissionEngine(
        configDirectory: configDirectory,
        downloadDirectory: options.downloadDirectory,
        restoreTorrents: false
    )
    cli = CLI(engine: engine, options: options)
    try cli.start()
} catch {
    print("Error: \(error.localizedDescription)")
    exit(1)
}

Task { @MainActor in
    for await event in cli.engine.events {
        cli.handle(event)
    }
}

let timer = DispatchSource.makeTimerSource(queue: .main)
timer.schedule(deadline: .now() + 1, repeating: 1)
timer.setEventHandler { MainActor.assumeIsolated { cli.tick() } }
timer.resume()

signal(SIGINT, SIG_IGN)
let interrupt = DispatchSource.makeSignalSource(signal: SIGINT, queue: .main)
interrupt.setEventHandler { MainActor.assumeIsolated { cli.stop(code: 130) } }
interrupt.resume()

// RunLoop (not dispatchMain) keeps the main queue on the main thread, as MainActor expects.
RunLoop.main.run()
