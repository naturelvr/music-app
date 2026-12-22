import Foundation
import Network

/// One HTTPS request over a chosen kind of address (0.29.1). `URLSession` and AVPlayer pick IPv4 or
/// IPv6 themselves for every connection, and can't be told which.
enum FamilyHTTP {
    enum Failure: LocalizedError {
        case badURL, noRoute, timeout, closedEarly

        var errorDescription: String? {
            switch self {
            case .badURL: "bad URL"
            case .noRoute: "no route"
            case .timeout: "timed out"
            case .closedEarly: "closed early"
            }
        }
    }

    /// `headOnly`: returns as soon as the status and headers are in, without waiting for the body.
    static func send(_ url: URL, over family: IPFamily, method: String = "GET", headers: [String: String] = [:],
                     body: Data? = nil, headOnly: Bool = false, timeout: TimeInterval = 8) async throws -> HTTPAnswer {
        guard url.scheme == "https", let host = url.host() else { throw Failure.badURL }
        var target = url.path(percentEncoded: true)
        if target.isEmpty { target = "/" }
        if let query = url.query(percentEncoded: true) { target += "?" + query }
        var head = "\(method) \(target) HTTP/1.1\r\nHost: \(host)\r\nConnection: close\r\nAccept-Encoding: identity\r\n"
        for (name, value) in headers { head += "\(name): \(value)\r\n" }
        if let body { head += "Content-Length: \(body.count)\r\n" }
        let exchange = Exchange(host: host, family: family, request: Data((head + "\r\n").utf8) + (body ?? Data()),
                                headOnly: headOnly, timeout: timeout)
        return try await withTaskCancellationHandler {
            try await exchange.run()
        } onCancel: {
            exchange.cancel()
        }
    }

    /// Everything after `init` happens on `queue`.
    private final class Exchange: @unchecked Sendable {
        private let queue = DispatchQueue(label: "family-http")
        private let connection: NWConnection
        private let request: Data
        private let headOnly: Bool
        private let timeout: TimeInterval
        private var received = Data()
        private var continuation: CheckedContinuation<HTTPAnswer, any Error>?
        private var result: Result<HTTPAnswer, any Error>?

        init(host: String, family: IPFamily, request: Data, headOnly: Bool, timeout: TimeInterval) {
            let tls = NWProtocolTLS.Options()
            sec_protocol_options_add_tls_application_protocol(tls.securityProtocolOptions, "http/1.1")
            let parameters = NWParameters(tls: tls)
            if let ip = parameters.defaultProtocolStack.internetProtocol as? NWProtocolIP.Options {
                ip.version = family == .v4 ? .v4 : .v6
            }
            connection = NWConnection(host: NWEndpoint.Host(host), port: .https, using: parameters)
            self.request = request
            self.headOnly = headOnly
            self.timeout = timeout
        }

        func run() async throws -> HTTPAnswer {
            try await withCheckedThrowingContinuation { continuation in
                queue.async { self.start(continuation) }
            }
        }

        func cancel() {
            queue.async { self.finish(.failure(CancellationError())) }
        }

        private func start(_ continuation: CheckedContinuation<HTTPAnswer, any Error>) {
            if let result {
                // Cancelled before it started.
                continuation.resume(with: result)
                return
            }
            self.continuation = continuation
            connection.stateUpdateHandler = { [weak self] state in
                guard let self else { return }
                switch state {
                case .ready:
                    self.connection.send(content: self.request, completion: .contentProcessed { [weak self] error in
                        if let error { self?.finish(.failure(error)) }
                    })
                    self.receive()
                case .waiting: self.finish(.failure(Failure.noRoute))
                case let .failed(error): self.finish(.failure(error))
                default: break
                }
            }
            connection.start(queue: queue)
            queue.asyncAfter(deadline: .now() + timeout) { [weak self] in self?.finish(.failure(Failure.timeout)) }
        }

        private func receive() {
            connection.receive(minimumIncompleteLength: 1, maximumLength: 256 * 1024) { [weak self] data, _, isLast, error in
                guard let self, self.result == nil else { return }
                if let data { self.received.append(data) }
                if let answer = HTTPAnswer(self.received), answer.isComplete || self.headOnly || isLast {
                    self.finish(.success(answer))
                } else if let error {
                    self.finish(.failure(error))
                } else if isLast {
                    self.finish(.failure(Failure.closedEarly))
                } else {
                    self.receive()
                }
            }
        }

        private func finish(_ result: Result<HTTPAnswer, any Error>) {
            guard self.result == nil else { return }
            self.result = result
            connection.stateUpdateHandler = nil
            connection.cancel()
            continuation?.resume(with: result)
            continuation = nil
        }
    }
}
