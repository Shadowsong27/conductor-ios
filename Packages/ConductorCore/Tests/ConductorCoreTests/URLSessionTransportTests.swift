import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
#if canImport(Glibc)
import Glibc
#elseif canImport(Darwin)
import Darwin
#endif
@testable import ConductorCore

private enum LoopbackServerError: Error {
    case posix(operation: String, code: Int32)
}

private final class WeakDelegateBox {
    weak var sessionDelegate: NoRedirectDelegate?
    weak var lineDelegate: NoRedirectDelegate?
}

private func sendOneRequestReleasingTransport(
    to server: LoopbackRedirectServer,
    box: WeakDelegateBox
) async throws -> Int {
    let transport = URLSessionTransport(timeout: 5)
    box.sessionDelegate = transport.redirectDelegate
    box.lineDelegate = transport.lineRedirectDelegate

    var request = URLRequest(url: try XCTUnwrap(URL(string: "\(server.origin)/start")))
    request.httpMethod = "GET"
    request.timeoutInterval = 5

    let response = try await transport.send(request)
    return response.statusCode
}

enum LoopbackReply {
    case http(String)
    case ndjsonStream
}

final class LoopbackRedirectServer: @unchecked Sendable {
    private let listenFD: Int32
    private let script: [LoopbackReply]?
    let port: UInt16
    let origin: String

    init(script: [LoopbackReply]? = nil) throws {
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
        self.script = script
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
            let reply = reply(at: requestCount)
            requestCount += 1
            switch reply {
            case .http(let response):
                _ = sendAll(clientFD, Data(response.utf8))
                close(clientFD)
            case .ndjsonStream:
                sendStreamingNDJSON(clientFD)
                close(clientFD)
            }
        }
        return requestCount
    }

    private func reply(at index: Int) -> LoopbackReply {
        if let script, index < script.count {
            return script[index]
        }
        if index == 0 {
            return .http(
                "HTTP/1.1 302 Found\r\n"
                    + "Location: \(origin)/redirected\r\n"
                    + "Content-Length: 0\r\n"
                    + "Connection: close\r\n\r\n"
            )
        }
        let body = "ok"
        return .http(
            "HTTP/1.1 200 OK\r\n"
                + "Content-Length: \(body.utf8.count)\r\n"
                + "Connection: close\r\n\r\n"
                + body
        )
    }

    private func sendStreamingNDJSON(_ fd: Int32) {
        let header = "HTTP/1.1 200 OK\r\n"
            + "Content-Type: application/x-ndjson\r\n"
            + "Transfer-Encoding: chunked\r\n\r\n"
        guard sendAll(fd, Data(header.utf8)) else {
            return
        }
        let line = "{\"type\":\"ping\"}\n"
        let chunk = String(line.utf8.count, radix: 16) + "\r\n" + line + "\r\n"
        let chunkData = Data(chunk.utf8)
        for _ in 0..<50 {
            guard sendAll(fd, chunkData) else {
                return
            }
            usleep(100_000)
        }
        _ = sendAll(fd, Data("0\r\n\r\n".utf8))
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
#if canImport(Darwin)
        var noSigPipe: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &noSigPipe, socklen_t(MemoryLayout<Int32>.size))
#endif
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

#if os(macOS)
private actor LineRecorder {
    private var lines: [String] = []

    func record(_ line: String) {
        lines.append(line)
    }

    func seenCount() -> Int {
        lines.count
    }
}
#endif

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

    func testReleasedTransportReleasesBothSessionDelegates() async throws {
        let server = try LoopbackRedirectServer()
        let countTask = Task { await server.run(maxRequests: 1) }
        let box = WeakDelegateBox()

        let status = try await sendOneRequestReleasingTransport(to: server, box: box)
        XCTAssertEqual(status, 302)
        let requestCount = await countTask.value
        XCTAssertEqual(requestCount, 1)

        let deadline = Date().addingTimeInterval(2)
        while (box.sessionDelegate != nil || box.lineDelegate != nil), Date() < deadline {
            try await Task<Never, Never>.sleep(nanoseconds: 20_000_000)
        }
        XCTAssertNil(box.sessionDelegate, "the request session did not release its delegate")
        XCTAssertNil(box.lineDelegate, "the line session did not release its delegate")
    }

    func testTemporaryDoNotMergeMutationProof() {
        XCTFail("TEMPORARY: deinit removed to observe testReleasedTransportReleasesBothSessionDelegates fail. Do not merge.")
    }

#if os(macOS)
    func testSendUntilStreamReturnsWhenReplyTurnsIntoNDJSONStream() async throws {
        let server = try LoopbackRedirectServer(script: [.ndjsonStream])
        let countTask = Task { await server.run(maxRequests: 1) }
        let transport = URLSessionTransport(timeout: 5)

        var request = URLRequest(url: try XCTUnwrap(URL(string: "\(server.origin)/stream")))
        request.httpMethod = "POST"
        request.timeoutInterval = 5

        let started = Date()
        let response = try await transport.sendUntilStream(request)
        let elapsed = Date().timeIntervalSince(started)
        let requestCount = await countTask.value

        XCTAssertEqual(response.statusCode, 200)
        XCTAssertTrue(response.body.isEmpty)
        XCTAssertLessThan(elapsed, 2, "waited for the NDJSON stream to end")
        XCTAssertEqual(requestCount, 1)
    }

    func testSendUntilStreamReadsFullJSONForNonStreamReply() async throws {
        let body = "{\"queued\": true}"
        let rawResponse = "HTTP/1.1 202 Accepted\r\n"
            + "Content-Type: application/json\r\n"
            + "Content-Length: \(body.utf8.count)\r\n"
            + "Connection: close\r\n\r\n"
            + body
        let server = try LoopbackRedirectServer(script: [.http(rawResponse)])
        let countTask = Task { await server.run(maxRequests: 1) }
        let transport = URLSessionTransport(timeout: 5)

        var request = URLRequest(url: try XCTUnwrap(URL(string: "\(server.origin)/send")))
        request.httpMethod = "POST"
        request.timeoutInterval = 5

        let response = try await transport.sendUntilStream(request)
        let requestCount = await countTask.value

        XCTAssertEqual(response.statusCode, 202)
        XCTAssertEqual(String(decoding: response.body, as: UTF8.self), body)
        XCTAssertEqual(requestCount, 1)
    }

    func testLinesDeliversNon2xxStatusAndBody() async throws {
        let body = "{\"detail\":{\"code\":\"bad_request\",\"message\":\"nope\"}}"
        let rawResponse = "HTTP/1.1 422 Unprocessable Entity\r\n"
            + "Content-Type: application/json\r\n"
            + "Content-Length: \(body.utf8.count)\r\n"
            + "Connection: close\r\n\r\n"
            + body
        let server = try LoopbackRedirectServer(script: [.http(rawResponse)])
        let countTask = Task { await server.run(maxRequests: 1) }
        let transport = URLSessionTransport(timeout: 5)

        var request = URLRequest(url: try XCTUnwrap(URL(string: "\(server.origin)/lines")))
        request.httpMethod = "POST"
        request.timeoutInterval = 5

        let stream = try await transport.lines(request)
        var received: [String] = []
        for try await line in stream.lines {
            received.append(line)
        }
        let requestCount = await countTask.value

        XCTAssertEqual(stream.statusCode, 422)
        XCTAssertEqual(received.joined(separator: "\n"), body)
        XCTAssertEqual(requestCount, 1)
    }

    func testLinesDeliversFirstNDJSONLineBeforeStreamEnds() async throws {
        let server = try LoopbackRedirectServer(script: [.ndjsonStream])
        let countTask = Task { await server.run(maxRequests: 1) }

        var request = URLRequest(url: try XCTUnwrap(URL(string: "\(server.origin)/stream")))
        request.httpMethod = "POST"
        request.timeoutInterval = 5

        // The transport is released when this helper returns, after the first line.
        // Finishing its tasks must let the in-flight stream deliver every remaining line.
        func openStreamAndReadFirstLine() async throws -> (
            first: String?,
            iterator: AsyncThrowingStream<String, any Error>.AsyncIterator
        ) {
            let transport = URLSessionTransport(timeout: 5)
            let stream = try await transport.lines(request)
            var iterator = stream.lines.makeAsyncIterator()
            let first = try await iterator.next()
            return (first, iterator)
        }

        let started = Date()
        let opened = try await openStreamAndReadFirstLine()
        let firstElapsed = Date().timeIntervalSince(started)
        let first = opened.first
        XCTAssertEqual(first, "{\"type\":\"ping\"}")
        XCTAssertLessThan(firstElapsed, 3, "waited for the stream to end before the first line")

        var iterator = opened.iterator
        var lineCount = first == nil ? 0 : 1
        while let _ = try await iterator.next() {
            lineCount += 1
        }
        let requestCount = await countTask.value
        XCTAssertEqual(lineCount, 50)
        XCTAssertEqual(requestCount, 1)
    }

    func testLinesCancellingConsumerStopsServerStream() async throws {
        let server = try LoopbackRedirectServer(script: [.ndjsonStream])
        let countTask = Task { await server.run(maxRequests: 1) }
        let transport = URLSessionTransport(timeout: 5)

        var request = URLRequest(url: try XCTUnwrap(URL(string: "\(server.origin)/stream")))
        request.httpMethod = "POST"
        request.timeoutInterval = 5

        let started = Date()
        let stream = try await transport.lines(request)
        let recorder = LineRecorder()
        let consumer = Task {
            do {
                for try await line in stream.lines {
                    await recorder.record(line)
                }
            } catch {
                // Cancellation or a closed stream ends the consumer.
            }
        }
        var sawFirstLine = false
        for _ in 0..<100 {
            let count = await recorder.seenCount()
            if count > 0 {
                sawFirstLine = true
                break
            }
            try await Task<Never, Never>.sleep(nanoseconds: 20_000_000)
        }
        XCTAssertTrue(sawFirstLine, "first NDJSON line did not arrive")
        consumer.cancel()
        await consumer.value
        let requestCount = await countTask.value
        let elapsed = Date().timeIntervalSince(started)

        XCTAssertEqual(requestCount, 1)
        XCTAssertLessThan(elapsed, 4, "server stream did not stop when the consumer was cancelled")
    }
#endif

    func testStubTransportUsesDefaultSendUntilStream() async throws {
        let expected = jsonResponse(202, "{\"queued\": true}")
        let transport = StubTransport(httpResponses: [expected])
        let request = URLRequest(url: try XCTUnwrap(URL(string: "https://conductor.test/send")))

        let response = try await transport.sendUntilStream(request)

        XCTAssertEqual(response, expected)
        XCTAssertEqual(transport.requests.count, 1)
    }
}
