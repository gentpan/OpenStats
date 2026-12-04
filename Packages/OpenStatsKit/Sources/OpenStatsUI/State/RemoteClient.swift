import Foundation
import Localization
import Network
import Security

/// 远程监控里的一台设备：另一台开着监控大屏服务的 Mac
public struct RemoteDevice: Codable, Sendable, Equatable, Identifiable {
    public var id: UUID
    public var name: String
    public var host: String
    public var port: Int
    public var token: String

    public init(id: UUID = UUID(), name: String, host: String, port: Int, token: String) {
        self.id = id
        self.name = name
        self.host = host
        self.port = port
        self.token = token
    }

    /// 地址栏里显示的写法：IPv6 加方括号
    var address: String {
        host.contains(":") ? "[\(host)]:\(port)" : "\(host):\(port)"
    }

    static let defaultPort = 8790

    /// 纯函数：解析用户输入的地址。接受 `192.168.1.5`、`192.168.1.5:8790`、`mac-mini.local:8791`、
    /// `[fe80::1]:8790`、裸 IPv6，以及粘贴来的 `http://host:port/`；不写端口时用 8790
    static func parseAddress(_ text: String) -> (host: String, port: Int)? {
        var value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        for scheme in ["http://", "https://"] where value.lowercased().hasPrefix(scheme) {
            value.removeFirst(scheme.count)
        }
        if let slash = value.firstIndex(of: "/") { value = String(value[..<slash]) }
        guard !value.isEmpty else { return nil }

        var host: String
        var portText: String?
        if value.hasPrefix("[") {
            guard let close = value.firstIndex(of: "]") else { return nil }
            host = String(value[value.index(after: value.startIndex)..<close])
            let rest = value[value.index(after: close)...]
            if !rest.isEmpty {
                guard rest.hasPrefix(":") else { return nil }
                portText = String(rest.dropFirst())
            }
            guard IPv6Address(host) != nil else { return nil }
        } else if value.filter({ $0 == ":" }).count > 1 {
            host = value
            guard IPv6Address(host) != nil else { return nil }
        } else if let colon = value.firstIndex(of: ":") {
            host = String(value[..<colon])
            portText = String(value[value.index(after: colon)...])
        } else {
            host = value
        }
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: ".-_:%"))
        guard !host.isEmpty, host.unicodeScalars.allSatisfy(allowed.contains) else { return nil }
        let port: Int
        if let portText {
            guard let parsed = Int(portText), (1...65_535).contains(parsed) else { return nil }
            port = parsed
        } else {
            port = defaultPort
        }
        return (host, port)
    }
}

/// 指标接口的访问令牌
enum DashboardToken {
    /// 32 个十六进制字符（128 位随机数）
    static func generate() -> String {
        var bytes = [UInt8](repeating: 0, count: 16)
        if SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) != errSecSuccess {
            var generator = SystemRandomNumberGenerator()
            bytes = bytes.map { _ in UInt8.random(in: .min ... .max, using: &generator) }
        }
        return bytes.map { String(format: "%02x", $0) }.joined()
    }

    /// 比较时间与内容无关，避免逐字符试出令牌；令牌为空时一律不匹配
    static func matches(_ candidate: String?, _ token: String) -> Bool {
        guard let candidate, !token.isEmpty else { return false }
        let left = Array(candidate.utf8)
        let right = Array(token.utf8)
        var difference = UInt8(left.count == right.count ? 0 : 1)
        for index in 0..<right.count {
            difference |= (index < left.count ? left[index] : 0) ^ right[index]
        }
        return difference == 0
    }
}

/// 读远程设备的 /api/v1/snapshot。直接用 Network.framework 发一个 HTTP/1.1 GET（对方是 Connection: close），
/// 不经过 URLSession，局域网 IP 与 .local 主机名都不受 ATS 限制
enum RemoteHTTP {
    struct Response: Equatable, Sendable {
        let status: Int
        let body: Data
    }

    enum Failure: Error, Equatable, Sendable {
        case unreachable(String)
        case timeout
        case invalidResponse
    }

    static let maxResponseBytes = 2_000_000

    /// 纯函数：请求报文
    static func requestData(host: String, port: Int, path: String, token: String?) -> Data {
        let hostHeader = host.contains(":") ? "[\(host)]:\(port)" : "\(host):\(port)"
        var text = "GET \(path) HTTP/1.1\r\nHost: \(hostHeader)\r\nAccept: application/json\r\nUser-Agent: OpenStats\r\nConnection: close\r\n"
        if let token, !token.isEmpty { text += "Authorization: Bearer \(token)\r\n" }
        return Data((text + "\r\n").utf8)
    }

    /// 纯函数：拆出状态码与正文；有 Content-Length 时按它截取
    static func parseResponse(_ data: Data) -> Response? {
        guard let headerEnd = data.range(of: Data("\r\n\r\n".utf8)) else { return nil }
        let head = String(decoding: data[..<headerEnd.lowerBound], as: UTF8.self)
        let lines = head.components(separatedBy: "\r\n")
        let statusParts = lines.first?.split(separator: " ") ?? []
        guard statusParts.count >= 2, statusParts[0].hasPrefix("HTTP/1."), let status = Int(statusParts[1]) else { return nil }
        var body = Data(data[headerEnd.upperBound...])
        for line in lines.dropFirst() {
            let pair = line.split(separator: ":", maxSplits: 1)
            if pair.count == 2, pair[0].lowercased() == "content-length",
               let length = Int(pair[1].trimmingCharacters(in: .whitespaces)), length >= 0 {
                guard body.count >= length else { return nil }
                body = body.prefix(length)
            }
        }
        return Response(status: status, body: body)
    }

    static func get(host: String, port: Int, path: String, token: String?, timeout: TimeInterval = 4) async -> Result<Response, Failure> {
        guard let nwPort = NWEndpoint.Port(rawValue: UInt16(clamping: port)) else { return .failure(.invalidResponse) }
        let connection = NWConnection(host: NWEndpoint.Host(host), port: nwPort, using: .tcp)
        let exchange = Exchange(connection: connection)
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                exchange.run(request: requestData(host: host, port: port, path: path, token: token), timeout: timeout) {
                    continuation.resume(returning: $0)
                }
            }
        } onCancel: {
            exchange.finish(.failure(.timeout))
        }
    }

    /// 一次请求的状态：结果只交出一次，之后连接取消
    private final class Exchange: @unchecked Sendable {
        private let lock = NSLock()
        private let connection: NWConnection
        private var buffer = Data()
        private var completion: (@Sendable (Result<Response, Failure>) -> Void)?
        private var finished = false

        init(connection: NWConnection) {
            self.connection = connection
        }

        func run(request: Data, timeout: TimeInterval, completion: @escaping @Sendable (Result<Response, Failure>) -> Void) {
            lock.lock()
            if finished {
                lock.unlock()
                completion(.failure(.timeout))
                return
            }
            self.completion = completion
            lock.unlock()

            connection.stateUpdateHandler = { [weak self] state in
                guard let self else { return }
                switch state {
                case .ready:
                    self.connection.send(content: request, completion: .contentProcessed { error in
                        if let error { self.finish(.failure(.unreachable(error.localizedDescription))) }
                    })
                    self.receive()
                case .failed(let error), .waiting(let error):
                    // waiting：拒绝连接、没有路由，局域网里不会自己好起来，直接算连不上
                    self.finish(.failure(.unreachable(error.localizedDescription)))
                default:
                    break
                }
            }
            connection.start(queue: .global())
            DispatchQueue.global().asyncAfter(deadline: .now() + timeout) { [weak self] in
                self?.finish(.failure(.timeout))
            }
        }

        private func receive() {
            connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] data, _, isComplete, error in
                guard let self else { return }
                self.lock.lock()
                if let data { self.buffer.append(data) }
                let snapshot = self.buffer
                self.lock.unlock()
                if snapshot.count > RemoteHTTP.maxResponseBytes {
                    self.finish(.failure(.invalidResponse))
                } else if isComplete || error != nil {
                    self.finish(RemoteHTTP.parseResponse(snapshot).map { .success($0) } ?? .failure(.invalidResponse))
                } else if Self.declaresLength(snapshot), let response = RemoteHTTP.parseResponse(snapshot) {
                    self.finish(.success(response))
                } else {
                    self.receive()
                }
            }
        }

        /// 有 Content-Length 且正文收全时不必等对方关连接
        /// （parseResponse 在正文不够长时返回 nil）
        private static func declaresLength(_ received: Data) -> Bool {
            guard let end = received.range(of: Data("\r\n\r\n".utf8)) else { return false }
            return String(decoding: received[..<end.lowerBound], as: UTF8.self).lowercased().contains("\r\ncontent-length:")
        }

        func finish(_ result: Result<Response, Failure>) {
            lock.lock()
            guard !finished else {
                lock.unlock()
                return
            }
            finished = true
            let completion = self.completion
            self.completion = nil
            lock.unlock()
            connection.stateUpdateHandler = nil
            connection.cancel()
            completion?(result)
        }
    }
}

/// 一台远程设备的连接状态
enum RemoteStatus: Equatable, Sendable {
    case connecting
    case online
    /// 连不上或超时，附带系统给的原因
    case offline(String)
    /// 令牌缺失或不对（401）
    case unauthorized
    /// 对方拒绝（403：不在同一局域网，或 Host 不被接受）
    case forbidden
    /// 对方不是支持远程监控的 OpenStats 版本（404 或数据读不懂）
    case incompatible

    var title: String {
        switch self {
        case .connecting: tr("连接中…")
        case .online: tr("在线")
        case .offline: tr("离线")
        case .unauthorized: tr("令牌错误")
        case .forbidden: tr("拒绝访问")
        case .incompatible: tr("版本不支持")
        }
    }

    var tone: Tone {
        switch self {
        case .connecting: .neutral
        case .online: .success
        case .offline: .error
        case .unauthorized, .forbidden, .incompatible: .warning
        }
    }

    /// 纯函数：把一次请求的结果归类
    static func evaluate(_ result: Result<RemoteHTTP.Response, RemoteHTTP.Failure>) -> (RemoteStatus, RemoteSnapshot?) {
        switch result {
        case .failure(.timeout):
            return (.offline(tr("连接超时")), nil)
        case .failure(.unreachable(let reason)):
            return (.offline(reason), nil)
        case .failure(.invalidResponse):
            return (.incompatible, nil)
        case .success(let response):
            switch response.status {
            case 200:
                guard let snapshot = RemoteSnapshot.decode(response.body) else { return (.incompatible, nil) }
                return (.online, snapshot)
            case 401: return (.unauthorized, nil)
            case 403: return (.forbidden, nil)
            default: return (.incompatible, nil)
            }
        }
    }
}
