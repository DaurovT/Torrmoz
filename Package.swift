// swift-tools-version: 6.0
// TorrMoz engine package. Run scripts/build-engine.sh once before `swift build`.

import Foundation
import PackageDescription

let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().path

let package = Package(
    name: "TorrMoz",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "TorrentEngine", targets: ["TorrentEngine"]),
        .executable(name: "torrmoz-cli", targets: ["torrmoz-cli"]),
    ],
    targets: [
        // C wrapper over libtransmission (C++). Exposes only engine_bridge.h to Swift.
        .target(
            name: "CTorrentEngine",
            cxxSettings: [
                .headerSearchPath("../../Vendor/transmission"),
            ],
            linkerSettings: [
                .unsafeFlags(["-L\(root)/build/lib"]),
                .linkedLibrary("transmission_all"),
                .linkedLibrary("curl"),
                .linkedLibrary("z"),
                .linkedFramework("Foundation"),
                .linkedFramework("CoreFoundation"),
                .linkedFramework("Security"),
                .linkedFramework("SystemConfiguration"),
            ]
        ),
        // Swift API the app uses: TorrentEngine protocol + TransmissionEngine.
        .target(
            name: "TorrentEngine",
            dependencies: ["CTorrentEngine"]
        ),
        // Stage 0 check: download a torrent from the terminal, no UI.
        .executableTarget(
            name: "torrmoz-cli",
            dependencies: ["TorrentEngine"]
        ),
    ],
    cxxLanguageStandard: .cxx17
)
