import Foundation

final class LocalStreamProxy: NSObject, URLSessionDataDelegate {
    static let shared = LocalStreamProxy()

    private var listenFD: Int32 = -1
    private var port: UInt16 = 0
    private let acceptQueue = DispatchQueue(label: "com.synology.dsaudio.proxy.accept")
    private let stateLock = NSLock()
    private var tasks: [Int: ProxyConnection] = [:]

    private lazy var session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 0
        return URLSession(configuration: config, delegate: self, delegateQueue: nil)
    }()

    private final class ProxyConnection {
        let clientFD: Int32
        var headersSent = false
        var closed = false
        let writeQueue = DispatchQueue(label: "com.synology.dsaudio.proxy.write")

        init(clientFD: Int32) {
            self.clientFD = clientFD
        }

        func closeSocket() {
            if !closed {
                closed = true
                Darwin.close(clientFD)
            }
        }
    }

    private override init() {
        super.init()
        startIfNeeded()
    }

    func proxiedURL(for remoteURL: URL) -> URL? {
        startIfNeeded()
        guard port > 0,
              let data = remoteURL.absoluteString.data(using: .utf8) else {
            return nil
        }
        let b64 = data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        var ext = "mp3"
        if let comps = URLComponents(url: remoteURL, resolvingAgainstBaseURL: false),
           let rawExt = comps.queryItems?.first(where: { $0.name == "ext" })?.value {
            let clean = rawExt.trimmingCharacters(in: CharacterSet(charactersIn: "."))
            if !clean.isEmpty { ext = clean }
        }
        return URL(string: "http://127.0.0.1:\(port)/stream.\(ext)?u=\(b64)")
    }

    private func startIfNeeded() {
        stateLock.lock()
        defer { stateLock.unlock() }
        if listenFD >= 0 && port > 0 { return }

        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { return }

        var yes: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &yes, socklen_t(MemoryLayout<Int32>.size))

        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = 0
        addr.sin_addr = in_addr(s_addr: inet_addr("127.0.0.1"))

        let bindRes = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                Darwin.bind(fd, sa, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bindRes == 0, listen(fd, 16) == 0 else {
            Darwin.close(fd)
            return
        }

        var boundAddr = sockaddr_in()
        var len = socklen_t(MemoryLayout<sockaddr_in>.size)
        let nameRes = withUnsafeMutablePointer(to: &boundAddr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                getsockname(fd, sa, &len)
            }
        }
        guard nameRes == 0 else {
            Darwin.close(fd)
            return
        }

        self.listenFD = fd
        self.port = UInt16(bigEndian: boundAddr.sin_port)

        acceptQueue.async { [weak self] in
            self?.acceptLoop()
        }
    }

    private func acceptLoop() {
        while listenFD >= 0 {
            var clientAddr = sockaddr_in()
            var addrLen = socklen_t(MemoryLayout<sockaddr_in>.size)
            let clientFD = withUnsafeMutablePointer(to: &clientAddr) { ptr in
                ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                    accept(listenFD, sa, &addrLen)
                }
            }
            if clientFD < 0 { continue }
            var noSigPipe: Int32 = 1
            setsockopt(clientFD, SOL_SOCKET, SO_NOSIGPIPE, &noSigPipe, socklen_t(MemoryLayout<Int32>.size))
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                self?.handleClient(clientFD)
            }
        }
    }

    private func handleClient(_ clientFD: Int32) {
        var buffer = [UInt8](repeating: 0, count: 8192)
        let bytesRead = recv(clientFD, &buffer, buffer.count, 0)
        guard bytesRead > 0,
              let reqStr = String(bytes: buffer[0..<bytesRead], encoding: .utf8) else {
            Darwin.close(clientFD)
            return
        }

        let lines = reqStr.components(separatedBy: "\r\n")
        guard let firstLine = lines.first else {
            Darwin.close(clientFD)
            return
        }
        let parts = firstLine.components(separatedBy: " ")
        guard parts.count >= 2,
              let comps = URLComponents(string: "http://127.0.0.1\(parts[1])"),
              let b64Raw = comps.queryItems?.first(where: { $0.name == "u" })?.value,
              let remoteURL = decodeBase64URL(b64Raw) else {
            sendSimpleError(clientFD, status: "400 Bad Request")
            return
        }

        var remoteReq = URLRequest(url: remoteURL)
        remoteReq.httpMethod = parts[0] == "HEAD" ? "HEAD" : "GET"
        for line in lines.dropFirst() {
            if let colon = line.firstIndex(of: ":") {
                let key = line[..<colon].trimmingCharacters(in: .whitespaces)
                let val = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                if key.caseInsensitiveCompare("Range") == .orderedSame {
                    remoteReq.setValue(val, forHTTPHeaderField: "Range")
                }
            }
        }

        let conn = ProxyConnection(clientFD: clientFD)
        let task = session.dataTask(with: remoteReq)
        stateLock.lock()
        tasks[task.taskIdentifier] = conn
        stateLock.unlock()
        task.resume()
    }

    private func decodeBase64URL(_ s: String) -> URL? {
        var b64 = s.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        let rem = b64.count % 4
        if rem > 0 { b64 += String(repeating: "=", count: 4 - rem) }
        guard let data = Data(base64Encoded: b64),
              let str = String(data: data, encoding: .utf8) else {
            return nil
        }
        return URL(string: str)
    }

    private func sendSimpleError(_ fd: Int32, status: String) {
        let resp = "HTTP/1.1 \(status)\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
        _ = resp.withCString { ptr in
            Darwin.send(fd, ptr, strlen(ptr), 0)
        }
        Darwin.close(fd)
    }

    private func writeAll(fd: Int32, data: Data) -> Bool {
        return data.withUnsafeBytes { rawBuf -> Bool in
            guard let base = rawBuf.baseAddress else { return true }
            var offset = 0
            while offset < data.count {
                let sent = Darwin.send(fd, base.advanced(by: offset), data.count - offset, 0)
                if sent <= 0 { return false }
                offset += sent
            }
            return true
        }
    }

    // MARK: - URLSessionDelegate & URLSessionDataDelegate

    func urlSession(
        _ session: URLSession,
        didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        if SynologyAPI.shared.trustSelfSigned,
           challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
           let trust = challenge.protectionSpace.serverTrust {
            completionHandler(.useCredential, URLCredential(trust: trust))
            return
        }
        completionHandler(.performDefaultHandling, nil)
    }

    func urlSession(
        _ session: URLSession,
        dataTask: URLSessionDataTask,
        didReceive response: URLResponse,
        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
    ) {
        stateLock.lock()
        let maybeConn = tasks[dataTask.taskIdentifier]
        stateLock.unlock()
        guard let conn = maybeConn, !conn.closed else {
            completionHandler(.cancel)
            return
        }

        if let http = response as? HTTPURLResponse {
            let reason = Self.asciiReasonPhrase(for: http.statusCode)
            var headerText = "HTTP/1.1 \(http.statusCode) \(reason)\r\n"
            let passthroughKeys = ["Content-Length", "Content-Range", "Accept-Ranges"]
            var hasAcceptRanges = false
            for key in passthroughKeys {
                if let val = http.allHeaderFields.first(where: { "\($0.key)".caseInsensitiveCompare(key) == .orderedSame })?.value {
                    headerText += "\(key): \(val)\r\n"
                    if key.caseInsensitiveCompare("Accept-Ranges") == .orderedSame {
                        hasAcceptRanges = true
                    }
                }
            }
            if !hasAcceptRanges && http.statusCode == 200 {
                headerText += "Accept-Ranges: bytes\r\n"
            }
            let rawMime = http.allHeaderFields.first(where: { "\($0.key)".caseInsensitiveCompare("Content-Type") == .orderedSame })?.value as? String
            let mime = Self.resolvedMimeType(raw: rawMime, url: dataTask.originalRequest?.url)
            headerText += "Content-Type: \(mime)\r\n"
            headerText += "Connection: close\r\n\r\n"

            if let headerData = headerText.data(using: .utf8) {
                conn.writeQueue.sync {
                    if !conn.closed {
                        if !self.writeAll(fd: conn.clientFD, data: headerData) {
                            conn.closeSocket()
                        } else {
                            conn.headersSent = true
                        }
                    }
                }
            }
        }
        completionHandler(conn.closed ? .cancel : .allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        stateLock.lock()
        let maybeConn = tasks[dataTask.taskIdentifier]
        stateLock.unlock()
        guard let conn = maybeConn else {
            dataTask.cancel()
            return
        }
        conn.writeQueue.async {
            guard !conn.closed else {
                dataTask.cancel()
                return
            }
            if !self.writeAll(fd: conn.clientFD, data: data) {
                conn.closeSocket()
                dataTask.cancel()
            }
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        stateLock.lock()
        let maybeConn = tasks.removeValue(forKey: task.taskIdentifier)
        stateLock.unlock()
        guard let conn = maybeConn else { return }
        conn.writeQueue.async {
            conn.closeSocket()
        }
    }

    private static func asciiReasonPhrase(for statusCode: Int) -> String {
        switch statusCode {
        case 200: return "OK"
        case 206: return "Partial Content"
        case 301: return "Moved Permanently"
        case 302: return "Found"
        case 400: return "Bad Request"
        case 401: return "Unauthorized"
        case 403: return "Forbidden"
        case 404: return "Not Found"
        case 416: return "Range Not Satisfiable"
        case 500: return "Internal Server Error"
        default: return "OK"
        }
    }

    private static func resolvedMimeType(raw: String?, url: URL?) -> String {
        if let raw = raw, !raw.isEmpty, raw.lowercased() != "application/octet-stream" {
            return raw
        }
        if let url = url,
           let comps = URLComponents(url: url, resolvingAgainstBaseURL: false),
           let extItem = comps.queryItems?.first(where: { $0.name == "ext" })?.value?.lowercased() {
            switch extItem {
            case ".mp3": return "audio/mpeg"
            case ".m4a", ".aac", ".mp4": return "audio/mp4"
            case ".flac": return "audio/flac"
            case ".wav": return "audio/wav"
            case ".aiff", ".aif": return "audio/aiff"
            default: break
            }
        }
        return raw ?? "audio/mpeg"
    }
}
