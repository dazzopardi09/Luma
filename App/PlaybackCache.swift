import Foundation

/// Each launch owns one directory so deferred startup cleanup cannot race
/// with a newly opened stream. A subsequent launch retries interrupted work.
final class PlaybackCache: @unchecked Sendable {
    static let shared = PlaybackCache(root: FileManager.default.temporaryDirectory)
    private let root: URL
    private let session: URL
    private let worker = DispatchQueue(label: "app.luma.cache.cleanup", qos: .utility)

    init(root: URL) {
        self.root = root
        session = root.appendingPathComponent("Luma-" + UUID().uuidString, isDirectory: true)
    }

    func removePreviousSessions() {
        worker.async { [root, session] in
            let fs = FileManager.default
            let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey]
            guard let folders = try? fs.contentsOfDirectory(at: root, includingPropertiesForKeys: Array(keys)) else { return }
            for url in folders {
                let name = url.lastPathComponent
                guard name != session.lastPathComponent, name.hasPrefix("Luma-"),
                      UUID(uuidString: String(name.dropFirst(5))) != nil,
                      let info = try? url.resourceValues(forKeys: keys),
                      info.isDirectory == true, info.isSymbolicLink == false else { continue }
                try? fs.removeItem(at: url)
            }
        }
    }

    func directory(for id: UUID) -> URL {
        session.appendingPathComponent(id.uuidString, isDirectory: true)
    }

    func discard(_ id: UUID) {
        let url = directory(for: id)
        worker.async { try? FileManager.default.removeItem(at: url) }
    }

    #if CACHE_TEST
    func drain() { worker.sync {} }
    func enqueueTestBarrier(_ gate: DispatchSemaphore) {
        worker.async { gate.wait() }
    }
    #endif
}
