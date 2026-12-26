import Foundation
import CryptoKit
import Combine

/// Keep full, validated HTTP ranges in Application Support. An interruption costs
/// at most the one range in flight. We never buffer the whole model in memory.
struct QwenInstaller: Sendable {
    let package: QwenPackage
    typealias Progress = @MainActor @Sendable (Int64) -> Void

    private func digest(of url: URL) throws -> String {
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        var hash = SHA256()
        while let data = try file.read(upToCount: 1_048_576), !data.isEmpty {
            try Task.checkCancellation()
            hash.update(data: data)
        }
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }

    private func fetch(_ item: QwenPackage.Asset, block: Range<Int64>, session: URLSession) async throws {
        var request = URLRequest(url: item.url)
        request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        if block.lowerBound > 0 || block.upperBound != item.size {
            request.setValue("bytes=\(block.lowerBound)-\(block.upperBound - 1)", forHTTPHeaderField: "Range")
        }
        let (tmp, response) = try await session.download(for: request)
        let fm = FileManager.default
        defer { try? fm.removeItem(at: tmp) }
        try Task.checkCancellation()
        let length = Int64(try tmp.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0)
        guard let http = response as? HTTPURLResponse, http.url?.scheme == "https",
              item.accepts(http.statusCode, contentRange: http.value(forHTTPHeaderField: "Content-Range"),
                           length: length, block: block) else { throw QwenFailure.network }
        let path = package.path(item)
        // A CDN may send the whole asset if Range is unsupported. Never append
        // such a response to the existing prefix.
        if http.statusCode == 200 || block.lowerBound == 0 {
            if fm.fileExists(atPath: path.path) { try fm.removeItem(at: path) }
            try fm.moveItem(at: tmp, to: path)
        } else {
            let output = try FileHandle(forWritingTo: path)
            defer { try? output.close() }
            guard try output.seekToEnd() == UInt64(block.lowerBound) else { throw QwenFailure.corrupt }
            let part = try Data(contentsOf: tmp, options: .mappedIfSafe)
            try output.write(contentsOf: part)
        }
    }

    func install(progress: @escaping Progress) async throws {
        let fm = FileManager.default
        var folder = package.directory
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        var flags = URLResourceValues()
        flags.isExcludedFromBackup = true
        try folder.setResourceValues(flags)
        let available = try folder.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
            .volumeAvailableCapacityForImportantUsage
        let reserve = 2 * QwenPackage.blockSize
        if let available, available < QwenPackage.size - package.downloaded + reserve { throw QwenFailure.space }
        if fm.fileExists(atPath: package.marker.path) { try fm.removeItem(at: package.marker) }
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.timeoutIntervalForRequest = 45
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }
        for item in QwenPackage.assets {
            var offset = package.bytes(item)
            while offset < item.size {
                try Task.checkCancellation()
                let block = item.nextBlock(from: offset)
                try await fetch(item, block: block, session: session)
                let written = package.bytes(item)
                guard written > offset else { throw QwenFailure.storage }
                offset = written
                await progress(package.downloaded)
            }
            guard try digest(of: package.path(item)) == item.digest else {
                try fm.removeItem(at: package.path(item))
                throw QwenFailure.corrupt
            }
        }
        try Task.checkCancellation()
        try QwenPackage.revision.write(to: package.marker, atomically: true, encoding: .utf8)
    }
}

@MainActor
final class QwenDownload: ObservableObject {
    let package: QwenPackage
    @Published private(set) var received: Int64
    @Published private(set) var installed: Bool
    @Published private(set) var running = false
    @Published private(set) var failure: QwenFailure?
    private var transfer: Task<Void, Never>?

    init(package: QwenPackage) {
        self.package = package
        received = package.downloaded
        installed = package.installed
    }

    func start(whenReady: @escaping @MainActor () -> Void) {
        guard !running else { return }
        if package.installed { installed = true; whenReady(); return }
        running = true
        failure = nil
        let installer = QwenInstaller(package: package)
        transfer = Task { [weak self] in
            do {
                try await installer.install { [weak self] bytes in self?.received = bytes }
            } catch {
                if !Task.isCancelled {
                    switch error {
                    case let reason as QwenFailure: self?.failure = reason
                    case let io as CocoaError where io.code == .fileWriteOutOfSpace: self?.failure = .space
                    case is URLError: self?.failure = .network
                    default: self?.failure = .storage
                    }
                }
            }
            guard let self else { return }
            self.received = self.package.downloaded
            self.installed = self.package.installed
            self.transfer = nil
            self.running = false
            if self.installed && !Task.isCancelled { whenReady() }
        }
    }

    func pause() { transfer?.cancel() }

    func remove() {
        guard !running else { return }
        do {
            try package.remove()
            failure = nil
        } catch { failure = .storage }
        installed = package.installed
        received = package.downloaded
    }
}
