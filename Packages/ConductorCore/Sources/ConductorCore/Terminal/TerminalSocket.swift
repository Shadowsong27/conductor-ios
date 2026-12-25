import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public enum TerminalSocketMessage: Sendable, Equatable {
    case binary(Data)
    case text(String)
}

public enum TerminalSocketError: Error, Equatable, Sendable {
    case refused(status: Int)
}

@MainActor
public protocol TerminalSocket: AnyObject {
    func send(_ message: TerminalSocketMessage) async throws
    func receive() async throws -> TerminalSocketMessage
    func close()
}

@MainActor
public final class URLSessionTerminalSocket: TerminalSocket {
    private let session: URLSession
    private let task: URLSessionWebSocketTask
    private let redirectDelegate: NoRedirectDelegate
    private var closed = false

    public init(request: URLRequest, timeout: TimeInterval = 30) {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieAcceptPolicy = .never
        configuration.httpShouldSetCookies = false
        configuration.httpCookieStorage = nil
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.timeoutIntervalForRequest = timeout
        let delegate = NoRedirectDelegate()
        self.redirectDelegate = delegate
        let session = URLSession(
            configuration: configuration,
            delegate: delegate,
            delegateQueue: nil
        )
        self.session = session
        self.task = session.webSocketTask(with: request)
        self.task.resume()
    }

    public func send(_ message: TerminalSocketMessage) async throws {
        switch message {
        case .binary(let data):
            try await task.send(.data(data))
        case .text(let text):
            try await task.send(.string(text))
        }
    }

    public func receive() async throws -> TerminalSocketMessage {
        do {
            let message = try await task.receive()
            switch message {
            case .data(let data):
                return .binary(data)
            case .string(let text):
                return .text(text)
            @unknown default:
                throw URLError(.cannotDecodeContentData)
            }
        } catch {
            if let http = task.response as? HTTPURLResponse, http.statusCode != 101 {
                throw TerminalSocketError.refused(status: http.statusCode)
            }
            throw error
        }
    }

    public func close() {
        guard !closed else {
            return
        }
        closed = true
        task.cancel(with: .goingAway, reason: nil)
        session.invalidateAndCancel()
    }
}
