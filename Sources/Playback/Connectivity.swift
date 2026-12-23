import Foundation
import Network
import os

/// Waits for the network without polling: an NWPathMonitor reports path
/// changes, and the wait ends on the first accepted one.
enum Connectivity {
    /// `signature()` without a network.
    static let offline = "offline"

    static func isOnline() async -> Bool {
        await firstStatus { _ in true } == .satisfied
    }

    static func waitUntilOnline() async {
        _ = await firstStatus { $0 == .satisfied }
    }

    /// The current network as a short label, e.g. "en0 wifi" or "pdp_ip0 cellular, utun4 other".
    /// A change between two labels means the device's network changed (Wi-Fi to mobile data,
    /// VPN on or off). A different VPN server on the same tunnel does not change it.
    static func signature() async -> String {
        let label = OSAllocatedUnfairLock<String?>(initialState: nil)
        _ = await firstStatus { _ in true } onPath: { path in
            let interfaces = path.availableInterfaces.map { "\($0.name) \(typeName($0.type))" }
            label.withLock { $0 = path.status == .satisfied ? interfaces.joined(separator: ", ") : offline }
        }
        return label.withLock { $0 } ?? "unknown"
    }

    /// Wi-Fi or cable, also with a VPN on top. Not a phone's hotspot, not Low Data Mode (0.46.0).
    static func isOnWiFi() async -> Bool {
        let answer = OSAllocatedUnfairLock(initialState: false)
        _ = await firstStatus { _ in true } onPath: { path in
            // The first one is the one in use; a VPN's own comes before it.
            let type = path.availableInterfaces.first { $0.type != .other }?.type
            let isFree = path.status == .satisfied && !path.isExpensive && !path.isConstrained
            answer.withLock { $0 = isFree && (type == .wifi || type == .wiredEthernet) }
        }
        return answer.withLock { $0 }
    }

    private static func typeName(_ type: NWInterface.InterfaceType) -> String {
        switch type {
        case .wifi: "wifi"
        case .cellular: "cellular"
        case .wiredEthernet: "wired"
        case .loopback: "loopback"
        case .other: "other"
        @unknown default: "unknown"
        }
    }

    private typealias Waiter = CheckedContinuation<NWPath.Status, Never>

    /// Owns the monitor and the waiting continuation; the lock makes resuming happen once.
    private final class Wait: @unchecked Sendable {
        let monitor = NWPathMonitor()
        private let waiter = OSAllocatedUnfairLock<Waiter?>(initialState: nil)

        func set(_ continuation: Waiter) {
            waiter.withLock { $0 = continuation }
        }

        func finish(_ status: NWPath.Status) {
            let continuation = waiter.withLock { (stored: inout Waiter?) -> Waiter? in
                let value = stored
                stored = nil
                return value
            }
            guard let continuation else { return }
            monitor.cancel()
            continuation.resume(returning: status)
        }
    }

    private static func firstStatus(where accept: @escaping @Sendable (NWPath.Status) -> Bool,
                                    onPath: (@Sendable (NWPath) -> Void)? = nil) async -> NWPath.Status {
        let wait = Wait()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: Waiter) in
                wait.set(continuation)
                if Task.isCancelled {
                    wait.finish(.unsatisfied)
                    return
                }
                wait.monitor.pathUpdateHandler = { path in
                    guard accept(path.status) else { return }
                    onPath?(path)
                    wait.finish(path.status)
                }
                wait.monitor.start(queue: DispatchQueue(label: "connectivity"))
            }
        } onCancel: {
            wait.finish(.unsatisfied)
        }
    }
}
