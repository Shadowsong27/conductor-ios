import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
#if canImport(Glibc)
import Glibc
#elseif canImport(Darwin)
import Darwin
#endif
import ConductorCore

private enum LoopbackServerError: Error {
    case posix(operation: String, code: Int32)
}

final class LoopbackRedirectServer: @unchecked Sendable {
    private let listenFD: Int32
    let port: UInt16
    let origin: String

    init() throws {
        let fd = socket(AF_INET, Self.streamSocketType, 0)
        guard fd >= 0 else {
            throw LoopbackServerError.posix(operation: "socket", code: errno)
        }
        var reuseAddress: Int32 = 1
        setsockopt(
            fd,
            SOL_SOCKET,
            SO_REUSEADDR,
            &reuseAddress,
            socklen_t(MemoryLayout<Int32>.size)
        )

        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = 0
        address.sin_addr = in_addr(s_addr: inet_addr("127.0.0.1"))
        let bindResult = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { socketAddress in
                bind(fd, socketAddress, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bindResult == 0 else {
            let code = errno
            close(fd)
            throw LoopbackServerError.posix(operation: "bind", code: code)
        }

        var bound = sockaddr_in()
        var boundLength = socklen_t(MemoryLayout<sockaddr_in>.size)
        let nameResult = withUnsafeMutablePointer(to: &bound) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { socketAddress in
                getsockname(fd, socketAddress, &boundLength)
            }
        }
        guard nameResult == 0 else {
            let code = errno
            close(fd)
            throw LoopbackServerError.posix(operation: "getsockname", code: code)
        }
        guard listen(fd, 4) == 0 else {
            let code = errno
            close(fd)
            throw LoopbackServerError.posix(operation: "listen", code: code)
        }

        self.listenFD = fd
        self.port = UInt16(bigEndian: bound.sin_port)
        self.origin = "http://127.0.0.1:\(port)"
    }

    func run(maxRequests: Int = 2) async -> Int {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(returning: self.serve(maxRequests: maxRequests))
            }
        }
    }

    private static var streamSocketType: Int32 {
#if canImport(Glibc)
        Int32(SOCK_STREAM.rawValue)
#else
        SOCK_STREAM
#endif
    }

    private func serve(maxRequests: Int) -> Int {
        defer { close(listenFD) }
        var requestCount = 0
        while requestCount < maxRequests {
            guard waitReadable(listenFD, timeoutMilliseconds: 1000) else {
                break
            }
            let clientFD = accept(listenFD, nil, nil)
            guard clientFD >= 0 else {
                break
            }
            configureTimeouts(clientFD)
            guard readRequestHeaders(clientFD) != nil else {
                close(clientFD)
                break
            }
            requestCount += 1
            let response: String
            if requestCount == 1 {
                response = "HTTP/1.1 302 Found\r\n"
                    + "Location: \(origin)/redirected\r\n"
                    + "Content-Length: 0\r\n"
                    + "Connection: close\r\n\r\n"
            } else {
                let body = "ok"
                response = "HTTP/1.1 200 OK\r\n"
                    + "Content-Length: \(body.utf8.count)\r\n"
                    + "Connection: close\r\n\r\n"
                    + body
            }
            _ = sendAll(clientFD, Data(response.utf8))
            close(clientFD)
        }
        return requestCount
    }

    private func waitReadable(_ fd: Int32, timeoutMilliseconds: Int32) -> Bool {
        var entry = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
        let result = poll(&entry, 1, timeoutMilliseconds)
        guard result > 0 else {
            return false
        }
        return (entry.revents & Int16(POLLIN)) != 0
    }

    private func configureTimeouts(_ fd: Int32) {
        var receiveTimeout = timeval(tv_sec: 2, tv_usec: 0)
        var sendTimeout = timeval(tv_sec: 2, tv_usec: 0)
        let size = socklen_t(MemoryLayout<timeval>.size)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &receiveTimeout, size)
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &sendTimeout, size)
    }

    private func readRequestHeaders(_ fd: Int32) -> Data? {
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        let terminator = Data("\r\n\r\n".utf8)
        while data.count < 32 * 1024 {
            let received = recv(fd, &buffer, buffer.count, 0)
            guard received > 0 else {
                return nil
            }
            data.append(contentsOf: buffer[0..<received])
            if data.range(of: terminator) != nil {
                return data
            }
        }
        return nil
    }

    private func sendAll(_ fd: Int32, _ data: Data) -> Bool {
#if canImport(Glibc)
        let flags = Int32(MSG_NOSIGNAL)
#else
        let flags: Int32 = 0
#endif
        var sent = 0
        return data.withUnsafeBytes { rawBuffer -> Bool in
            guard let base = rawBuffer.bindMemory(to: UInt8.self).baseAddress else {
                return false
            }
            while sent < data.count {
                let result = send(fd, base + sent, data.count - sent, flags)
                guard result > 0 else {
                    return false
                }
                sent += result
            }
            return true
        }
    }
}

final class URLSessionTransportTests: XCTestCase {
    func testURLSessionTransportRefusesRedirectsAndMakesOneRequest() async throws {
        let server = try LoopbackRedirectServer()
        let countTask = Task { await server.run() }
        let transport = URLSessionTransport(timeout: 5)

        var request = URLRequest(url: try XCTUnwrap(URL(string: "\(server.origin)/start")))
        request.httpMethod = "GET"
        request.timeoutInterval = 5

        let response = try await transport.send(request)
        let requestCount = await countTask.value

        XCTAssertEqual(response.statusCode, 302)
        XCTAssertEqual(requestCount, 1)
    }
}
