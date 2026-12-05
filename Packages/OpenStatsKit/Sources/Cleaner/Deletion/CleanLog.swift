import Foundation

/// 删除记录：每次移到废纸篓或删除都追加一行 JSON 到 ~/Library/Logs/OpenStats/cleanup.log，导出诊断信息时会带上
public struct CleanLog: Sendable {
    public let url: URL

    public init(url: URL = URL(fileURLWithPath: NSHomeDirectory() + "/Library/Logs/OpenStats/cleanup.log")) {
        self.url = url
    }

    func record(request: DeletionRequest, outcome: DeletionOutcome, run: String) {
        var entry: [String: Any] = [
            "time": ISO8601DateFormatter().string(from: Date()),
            "run": run,
            "rule": request.label,
            "path": request.url.path,
            "bytes": request.size,
            "mode": request.mode.rawValue,
        ]
        switch outcome {
        case .removed(let trashedTo):
            entry["action"] = request.mode == .trash ? "trash" : "delete"
            if let trashedTo { entry["trashedTo"] = trashedTo.path }
        case .wouldRemove:
            entry["action"] = "dry-run"
        case .blocked(let block):
            entry["action"] = "skip"
            entry["reason"] = block.code
            entry["detail"] = block.description
        case .failed(let message):
            entry["action"] = "fail"
            entry["detail"] = message
        }
        guard var data = try? JSONSerialization.data(withJSONObject: entry, options: [.sortedKeys]) else { return }
        data.append(0x0A)

        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let handle = try? FileHandle(forWritingTo: url) {
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: data)
        } else {
            try? data.write(to: url)
        }
    }
}
