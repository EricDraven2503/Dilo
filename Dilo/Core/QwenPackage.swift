import Foundation

enum TutorKind: String, Codable, Sendable {
    case apple, qwen, automatic

    func resolved(appleReady: Bool) -> TutorKind {
        self == .automatic ? (appleReady ? .apple : .qwen) : self
    }
}

enum QwenFailure: String, Error, CaseIterable {
    case space = "qSpace"
    case corrupt = "qCorrupt"
    case network = "qNetwork"
    case storage = "storage"
    case unsupported = "qUnsupported"
    case memory = "qMemory"
    case missing = "qMissing"
}

// Only files from this immutable MLX conversion are accepted. The large weights
// are requested last so the earlier progress is retained even on small devices.
struct QwenPackage: Sendable {
    struct Asset: Sendable {
        let name: String
        let size: Int64
        let digest: String
        var url: URL {
            URL(string: "https://huggingface.co/mlx-community/Qwen3-1.7B-4bit/resolve/\(revision)/\(name)")!
        }
        func nextBlock(from offset: Int64) -> Range<Int64> {
            offset..<min(size, offset + blockSize)
        }
        func accepts(_ status: Int, contentRange: String?, length: Int64, block: Range<Int64>) -> Bool {
            guard length > 0 else { return false }
            if status == 200 { return length == size }
            return status == 206 && length == block.upperBound - block.lowerBound &&
                contentRange == "bytes \(block.lowerBound)-\(block.upperBound - 1)/\(size)"
        }
    }

    static let revision = "3b1b1768f8f8cf8351c712464f906e86c2b8269e"
    static let blockSize: Int64 = 16 * 1024 * 1024
    static let assets = [
        Asset(name: "config.json", size: 937, digest: "507a6701220524eb8b283425bf0856a9ae4f21f4052e563896ddd668994b1dc7"),
        Asset(name: "tokenizer_config.json", size: 9706, digest: "253153d0738ceb4c668d2eff957714dd2bea0b56de772a9fdccd96cbf517e6a0"),
        Asset(name: "tokenizer.json", size: 11422654, digest: "aeb13307a71acd8fe81861d94ad54ab689df773318809eed3cbe794b4492dae4"),
        Asset(name: "special_tokens_map.json", size: 613, digest: "76862e765266b85aa9459767e33cbaf13970f327a0e88d1c65846c2ddd3a1ecd"),
        Asset(name: "added_tokens.json", size: 707, digest: "c0284b582e14987fbd3d5a2cb2bd139084371ed9acbae488829a1c900833c680"),
        Asset(name: "merges.txt", size: 1671853, digest: "8831e4f1a044471340f7c0a83d7bd71306a5b867e95fd870f74d0c5308a904d5"),
        Asset(name: "vocab.json", size: 2776833, digest: "ca10d7e9fb3ed18575dd1e277a2579c16d108e32f27439684afa0e10b1440910"),
        Asset(name: "model.safetensors.index.json", size: 49731, digest: "1e3058d4ba4b04e4de35b74467725cbef90ff022198404218e48f21adc9cfa15"),
        Asset(name: "model.safetensors", size: 968080210, digest: "0e86d9677e519323849eac1bc272caae88567a481ff188c431f70be543d9995f")
    ]
    static let size = assets.reduce(Int64(0)) { $0 + $1.size }
    let directory: URL

    init(root: URL) {
        directory = root.appendingPathComponent("Qwen3-1.7B-4bit", isDirectory: true)
    }

    var marker: URL { directory.appendingPathComponent(".installed") }
    func path(_ file: Asset) -> URL { directory.appendingPathComponent(file.name) }
    func bytes(_ asset: Asset) -> Int64 {
        guard let n = try? path(asset).resourceValues(forKeys: [.fileSizeKey]).fileSize else { return 0 }
        return Int64(n) <= asset.size ? Int64(n) : 0
    }
    var downloaded: Int64 { Self.assets.reduce(0) { $0 + bytes($1) } }
    var installed: Bool {
        (try? String(contentsOf: marker, encoding: .utf8)) == Self.revision && downloaded == Self.size
    }

    func remove() throws {
        if FileManager.default.fileExists(atPath: directory.path) {
            try FileManager.default.removeItem(at: directory)
        }
    }
}
