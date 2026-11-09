import Foundation
import Observation
import TorrentEngine

/// One torrent waiting in the add window (PRD P2, US1, US2).
/// The torrent is already in the engine, paused, so its file list is real;
/// "Отмена" removes it again.
@MainActor
@Observable
final class AddRequest: Identifiable {
    let id = UUID()
    let torrentID: TorrentID
    let isMagnet: Bool
    private(set) var name: String
    private(set) var files: [TorrentFile] = []
    var wanted: [Bool] = []
    var folder: URL {
        didSet { updateFreeSpace() }
    }
    private(set) var hasMetadata: Bool
    var expanded: Set<String> = []
    private(set) var freeBytes: Int64?

    init(torrentID: TorrentID, isMagnet: Bool, name: String, folder: URL) {
        self.torrentID = torrentID
        self.isMagnet = isMagnet
        self.name = name
        self.folder = folder
        hasMetadata = false
        updateFreeSpace()
    }

    /// Called when the file list is known (right away for .torrent, later for magnet links).
    func load(name: String, files: [TorrentFile]) {
        self.name = name
        self.files = files
        wanted = files.map(\.wanted)
        hasMetadata = true
        // Folders start open unless the list is long; then only the first level is open.
        let folders = tree(expandAll: true).filter(\.isFolder)
        expanded = Set((files.count <= 60 ? folders : folders.filter { $0.depth == 0 }).map(\.id))
    }

    var totalBytes: UInt64 { files.reduce(0) { $0 + $1.length } }
    var selectedBytes: UInt64 {
        zip(files, wanted).reduce(0) { $0 + ($1.1 ? $1.0.length : 0) }
    }
    var selectedCount: Int { wanted.filter { $0 }.count }
    var notEnoughSpace: Bool {
        guard let freeBytes else { return false }
        return Int64(clamping: selectedBytes) > freeBytes
    }

    var unwantedIndices: [Int] { wanted.indices.filter { !wanted[$0] } }

    func setWanted(_ indices: [Int], _ value: Bool) {
        for index in indices where wanted.indices.contains(index) {
            wanted[index] = value
        }
    }

    func toggleExpanded(_ folderID: String) {
        if expanded.contains(folderID) { expanded.remove(folderID) } else { expanded.insert(folderID) }
    }

    private func updateFreeSpace() {
        freeBytes = ErrorText.freeSpace(at: folder)
    }

    // MARK: File tree

    struct Row: Identifiable, Equatable {
        let id: String
        let name: String
        let depth: Int
        let isFolder: Bool
        let isExpanded: Bool
        let fileIndices: [Int]
        let size: UInt64
    }

    /// Visible rows: folders first, then files, nested by path.
    func tree(expandAll: Bool = false) -> [Row] {
        // Multi-file torrents put everything under one folder named like the torrent; skip it.
        let paths = files.map { $0.path.split(separator: "/").map(String.init) }
        let dropRoot = paths.count > 1 && Set(paths.compactMap { $0.count > 1 ? $0.first : nil }).count == 1
            && paths.allSatisfy { $0.count > 1 }
        let trimmed = paths.map { dropRoot ? Array($0.dropFirst()) : $0 }

        final class Node {
            var folders: [String: Node] = [:]
            var order: [String] = []
            var files: [(name: String, index: Int)] = []
        }
        let root = Node()
        for (index, parts) in trimmed.enumerated() {
            var node = root
            for folder in parts.dropLast() {
                if node.folders[folder] == nil {
                    node.folders[folder] = Node()
                    node.order.append(folder)
                }
                node = node.folders[folder]!
            }
            node.files.append((parts.last ?? files[index].path, index))
        }

        func indices(_ node: Node) -> [Int] {
            node.files.map(\.index) + node.order.flatMap { indices(node.folders[$0]!) }
        }

        var rows: [Row] = []
        func walk(_ node: Node, path: String, depth: Int) {
            for folder in node.order {
                let child = node.folders[folder]!
                let id = path + "/" + folder
                let all = indices(child)
                let open = expandAll || expanded.contains(id)
                rows.append(Row(id: id, name: folder, depth: depth, isFolder: true, isExpanded: open,
                                fileIndices: all, size: all.reduce(0) { $0 + files[$1].length }))
                if open { walk(child, path: id, depth: depth + 1) }
            }
            for file in node.files {
                rows.append(Row(id: "#\(file.index)", name: file.name, depth: depth, isFolder: false, isExpanded: false,
                                fileIndices: [file.index], size: files[file.index].length))
            }
        }
        walk(root, path: "", depth: 0)
        return rows
    }

    var folderCount: Int { tree(expandAll: true).filter(\.isFolder).count }
}
