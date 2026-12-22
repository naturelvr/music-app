/// Asks the same question over several new connections and takes the first good answer. Used after
/// YouTube's bot check, which depends on the connection and not on the request.
enum ConnectionRace {
    /// Two at once, then two more: about half a second at worst, less than YouTubeKit needs.
    static let rounds = [2, 2]
    static var total: Int { rounds.reduce(0, +) }

    /// `attempt` gets the number of its connection, from 0, and returns nil when it fails. Returns the
    /// first accepted answer and how many connections were tried; nil when none was accepted or the
    /// task was cancelled. All attempts have ended by then.
    static func first<Answer: Sendable>(
        rounds: [Int] = rounds,
        attempt: @escaping @Sendable (Int) async -> Answer?,
        isAccepted: @Sendable (Answer) -> Bool
    ) async -> (answer: Answer, tried: Int)? {
        var tried = 0
        for count in rounds {
            guard !Task.isCancelled else { return nil }
            let numbers = tried..<(tried + count)
            tried += count
            let accepted = await withTaskGroup(of: Answer?.self) { group -> Answer? in
                for number in numbers { group.addTask { await attempt(number) } }
                for await answer in group {
                    if let answer, isAccepted(answer) {
                        group.cancelAll()
                        return answer
                    }
                }
                return nil
            }
            if let accepted { return (accepted, tried) }
        }
        return nil
    }

    /// iOS's short protocol names, as people write them.
    static func name(of networkProtocol: String?) -> String {
        switch networkProtocol {
        case "h3": "HTTP/3"
        case "h2": "HTTP/2"
        case "http/1.1": "HTTP/1.1"
        case let other?: other
        case nil: "unknown connection"
        }
    }
}
