import Foundation
import UIKit

// MARK: - Remote touch protocol (live viewer -> simulator app)

protocol DGRemoteTouchable: AnyObject {
    func dgRemoteTouchBegan(id: Int, point: CGPoint)
    func dgRemoteTouchMoved(id: Int, point: CGPoint)
    func dgRemoteTouchEnded(id: Int, point: CGPoint, cancelled: Bool)
}

/// Tiny HTTP/1.1 server bound to 127.0.0.1:8091 inside the simulator app.
/// The Mac-side live.py relays /touch and /frame.jpg from the public tunnel to it,
/// so the viewer can watch the real render and drive touches even when CoreSimulator
/// screen capture is overloaded.
final class DGControlServer {
    static let shared = DGControlServer()
    static let port: UInt16 = 8091

    private var listenFD: Int32 = -1
    private var started = false
    private let acceptQueue = DispatchQueue(label: "dg.control.accept")
    private let clientQueue = DispatchQueue(label: "dg.control.clients", attributes: .concurrent)
    private let frameLock = NSLock()
    private var lastFrame: Data?
    private var lastFrameTime: CFTimeInterval = 0

    func start() {
        guard !started else { return }
        started = true
        acceptQueue.async { [weak self] in self?.run() }
    }

    private func run() {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        if fd < 0 { return }
        var yes: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &yes, socklen_t(MemoryLayout<Int32>.size))
        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = Self.port.bigEndian
        addr.sin_addr.s_addr = inet_addr("127.0.0.1")
        let br = withUnsafePointer(to: &addr) { p in
            p.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
        if br != 0 {
            close(fd)
            return
        }
        if listen(fd, 32) != 0 {
            close(fd)
            return
        }
        listenFD = fd
        while true {
            var caddr = sockaddr_in()
            var clen = socklen_t(MemoryLayout<sockaddr_in>.size)
            let cfd = withUnsafeMutablePointer(to: &caddr) { p in
                p.withMemoryRebound(to: sockaddr.self, capacity: 1) { accept(fd, $0, &clen) }
            }
            if cfd < 0 {
                if errno == EINTR { continue }
                usleep(20_000)
                continue
            }
            clientQueue.async { [weak self] in self?.handle(cfd) }
        }
    }

    private func handle(_ fd: Int32) {
        defer { close(fd) }
        var tv = timeval(tv_sec: 2, tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        var tvw = timeval(tv_sec: 3, tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tvw, socklen_t(MemoryLayout<timeval>.size))

        var data = Data()
        let cap = 8192
        var buf = [UInt8](repeating: 0, count: cap)
        var headerEnd: Range<Data.Index>? = nil
        var contentLength = 0
        while true {
            let n = recv(fd, &buf, cap, 0)
            if n <= 0 { break }
            data.append(buf, count: n)
            if headerEnd == nil, let r = data.range(of: Data([13, 10, 13, 10])) {
                headerEnd = r
                let head = String(decoding: data[..<r.lowerBound], as: UTF8.self)
                for line in head.split(separator: "\r\n") {
                    let parts = line.split(separator: ":", maxSplits: 1)
                    if parts.count == 2 && parts[0].trimmingCharacters(in: .whitespaces).lowercased() == "content-length" {
                        contentLength = Int(parts[1].trimmingCharacters(in: .whitespaces)) ?? 0
                    }
                }
            }
            if let r = headerEnd {
                if data.count - r.upperBound >= contentLength { break }
            }
            if data.count > 1_000_000 { break }
        }
        guard let r = headerEnd else {
            sendText(fd, 400, "text/plain", "bad request")
            return
        }
        let head = String(decoding: data[..<r.lowerBound], as: UTF8.self)
        let first = head.split(separator: "\r\n").first.map(String.init) ?? ""
        let parts = first.split(separator: " ")
        guard parts.count >= 2 else {
            sendText(fd, 400, "text/plain", "bad request")
            return
        }
        let method = parts[0].uppercased()
        let target = String(parts[1])
        let path = target.split(separator: "?", maxSplits: 1).first.map(String.init) ?? target
        let body = data.subdata(in: r.upperBound..<data.endIndex)

        switch path {
        case "/health":
            sendText(fd, 200, "application/json", "{\"ok\":true}")
        case "/touch":
            guard method == "POST" else { sendText(fd, 405, "text/plain", "method"); return }
            handleTouch(fd, body)
        case "/frame.jpg":
            handleFrame(fd, target: target)
        default:
            sendText(fd, 404, "application/json", "{\"ok\":false,\"error\":\"not found\"}")
        }
    }

    private func handleTouch(_ fd: Int32, _ body: Data) {
        guard let obj = try? JSONSerialization.jsonObject(with: body),
              let j = obj as? [String: Any] else {
            sendText(fd, 400, "application/json", "{\"ok\":false,\"error\":\"bad json\"}")
            return
        }
        let phase = (j["phase"] as? String) ?? "began"
        let id = (j["id"] as? NSNumber)?.intValue ?? 1
        let x = (j["x"] as? NSNumber)?.doubleValue ?? 0.5
        let y = (j["y"] as? NSNumber)?.doubleValue ?? 0.5
        DispatchQueue.main.async {
            StageVC.current?.dgRemoteTouch(phase: phase, id: id, nx: x, ny: y)
        }
        sendText(fd, 200, "application/json", "{\"ok\":true}")
    }

    private func handleFrame(_ fd: Int32, target: String) {
        // Optional short cache so a burst of viewers does not multiply CPU cost.
        let now = CACurrentMediaTime()
        frameLock.lock()
        let cached = lastFrame
        let age = now - lastFrameTime
        frameLock.unlock()
        if let c = cached, age < 0.03 {
            sendData(fd, 200, "image/jpeg", c)
            return
        }
        var jpeg: Data?
        DispatchQueue.main.sync {
            jpeg = StageVC.current?.snapshotJPEG(maxWidth: 1280, quality: 0.62)
        }
        if let j = jpeg, !j.isEmpty {
            frameLock.lock()
            lastFrame = j
            lastFrameTime = CACurrentMediaTime()
            frameLock.unlock()
            sendData(fd, 200, "image/jpeg", j)
        } else {
            sendText(fd, 503, "text/plain", "no frame")
        }
    }

    private func sendText(_ fd: Int32, _ code: Int, _ ctype: String, _ s: String) {
        sendData(fd, code, ctype, Data(s.utf8))
    }

    private func sendData(_ fd: Int32, _ code: Int, _ ctype: String, _ body: Data) {
        let reason: String
        switch code {
        case 200: reason = "OK"
        case 400: reason = "Bad Request"
        case 404: reason = "Not Found"
        case 405: reason = "Method Not Allowed"
        default: reason = "Error"
        }
        var head = "HTTP/1.1 \(code) \(reason)\r\n"
        head += "Content-Type: \(ctype)\r\n"
        head += "Content-Length: \(body.count)\r\n"
        head += "Cache-Control: no-store, no-cache, must-revalidate, max-age=0\r\n"
        head += "Access-Control-Allow-Origin: *\r\n"
        head += "Connection: close\r\n\r\n"
        var out = Data(head.utf8)
        out.append(body)
        out.withUnsafeBytes { (ptr: UnsafeRawBufferPointer) in
            guard let base = ptr.baseAddress else { return }
            var sent = 0
            while sent < out.count {
                let n = send(fd, base + sent, out.count - sent, 0)
                if n <= 0 { break }
                sent += n
            }
        }
    }
}
