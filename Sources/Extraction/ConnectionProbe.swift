import Foundation
import Synchronization

/// Notes which protocol one request used ("h3", "h2"), for the debug screen.
final class ConnectionProbe: NSObject, URLSessionTaskDelegate {
    private let used = Mutex<String?>(nil)

    var networkProtocol: String? { used.withLock { $0 } }

    func urlSession(_ session: URLSession, task: URLSessionTask, didFinishCollecting metrics: URLSessionTaskMetrics) {
        let name = metrics.transactionMetrics.last?.networkProtocolName
        used.withLock { $0 = name }
    }
}
