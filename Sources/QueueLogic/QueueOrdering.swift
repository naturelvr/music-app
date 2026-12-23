import Foundation

/// Play-order changes of the queue (0.14.0), as pure functions over entry IDs, so they can be
/// tested without the app (`swift test`, `Tests/QueueLogicTests`). Foundation only.
///
/// Terms:
/// - `order`: the play order (shuffled when shuffle is on). `current` is the index of the playing song.
/// - "shown" (`shown(order:current:wrap:)`): the songs after the playing one, in the order they
///   will play. With repeat all (`wrap`), the songs before the playing one follow after the last
///   (Nikola approved, 16 Dec). The queue lists exactly this.
/// - `isUserAdded`: the entry's source tag is userAdded (Add to Queue).
///
/// The list rule (Nikola, 16 Dec): when a song of a list is tapped, the queue is the whole list and
/// the next song is the list's next one; songs added with Add to Queue play right after the
/// playing song, in the order they were added, then the list continues where it was.
enum QueueOrdering {
    /// The songs after `order[current]`, in play order; with `wrap`, then the songs before it.
    static func shown(order: [UUID], current: Int, wrap: Bool) -> [UUID] {
        guard order.indices.contains(current) else { return [] }
        let after = Array(order[(current + 1)...])
        return wrap ? after + order[..<current] : after
    }

    /// Rebuilds the play order from a changed shown list, keeping the playing song at index
    /// `current`. Without `wrap` the songs before the playing one stay as they are; with `wrap`,
    /// the first `order.count - current - 1` shown songs go after the playing song and the rest
    /// before it, so `current` doesn't change.
    /// `newShown` must hold the same IDs as the old shown list (any order).
    static func rebuild(order: [UUID], current: Int, wrap: Bool, newShown: [UUID]) -> [UUID] {
        guard order.indices.contains(current) else { return order }
        let playing = order[current]
        if wrap {
            let afterCount = order.count - current - 1
            guard newShown.count == order.count - 1 else { return order }
            return Array(newShown[afterCount...]) + [playing] + newShown[..<afterCount]
        }
        return Array(order[..<current]) + [playing] + newShown
    }

    /// Add to Queue: `added` goes right after the playing song and after the user-added songs that
    /// already follow it, in the order given. No playing song (`current` nil or not found): at the end.
    static func insertUserAdded(_ added: [UUID], into order: [UUID], after current: UUID?,
                                isUserAdded: (UUID) -> Bool) -> [UUID] {
        guard let current, let at = order.firstIndex(of: current) else { return order + added }
        var index = at + 1
        while index < order.count && isUserAdded(order[index]) { index += 1 }
        var result = order
        result.insert(contentsOf: added, at: index)
        return result
    }

    /// Drag: moves `id` to position `to` of the shown list (0 = right after the playing song).
    /// Returns nil if `id` isn't shown.
    static func move(_ id: UUID, to: Int, order: [UUID], current: Int, wrap: Bool) -> [UUID]? {
        var list = shown(order: order, current: current, wrap: wrap)
        guard let from = list.firstIndex(of: id) else { return nil }
        list.remove(at: from)
        list.insert(id, at: min(max(to, 0), list.count))
        return rebuild(order: order, current: current, wrap: wrap, newShown: list)
    }

    /// Remove: the selected songs leave the order. The playing song is never removed.
    /// Returns the new order and the playing song's new index.
    static func remove(_ selected: Set<UUID>, order: [UUID], current: Int) -> (order: [UUID], current: Int) {
        guard order.indices.contains(current) else { return (order, current) }
        let playing = order[current]
        let result = order.filter { $0 == playing || !selected.contains($0) }
        return (result, result.firstIndex(of: playing) ?? 0)
    }

    /// Tapping a row in the queue: that song plays next. User-added songs between the playing
    /// song and the tapped one would be skipped, so they move to right after the tapped song, in
    /// their order. Returns the new order (the playing song keeps its index; the caller starts the
    /// tapped song), or nil if `target` isn't shown.
    static func jump(to target: UUID, order: [UUID], current: Int, wrap: Bool,
                     isUserAdded: (UUID) -> Bool) -> [UUID]? {
        let list = shown(order: order, current: current, wrap: wrap)
        guard let t = list.firstIndex(of: target) else { return nil }
        let pending = list[..<t].filter(isUserAdded)
        let before = list[..<t].filter { !isUserAdded($0) }
        let after = list[(t + 1)...]
        let newShown = Array(before) + [target] + pending + after
        return rebuild(order: order, current: current, wrap: wrap, newShown: newShown)
    }

    /// Without internet (0.43.0): the song that plays after `index` is the next one that can (on the
    /// phone), with `wrap` from the start again, possibly `index` itself. When none is left it is the
    /// ordinary next song, which waits for the internet.
    static func nextOffline(after index: Int, count: Int, wrap: Bool, isSkipped: (Int) -> Bool,
                            canPlay: (Int) -> Bool) -> Int? {
        let after = index + 1 < count ? Array((index + 1)..<count) : []
        let candidates = (after + (wrap ? Array(0..<count) : [])).filter { !isSkipped($0) }
        return candidates.first(where: canPlay) ?? candidates.first
    }

    /// Shuffle on: the playing song first, then the user-added songs still to play (in their play
    /// order), then everything else in `shuffled` order (the caller shuffles, Fisher-Yates).
    /// Already played user-added songs are part of the shuffled rest, not replayed next.
    static func shuffleOn(order: [UUID], current: Int, isUserAdded: (UUID) -> Bool,
                          shuffle: ([UUID]) -> [UUID]) -> [UUID] {
        guard order.indices.contains(current) else { return shuffle(order) }
        let playing = order[current]
        let pending = order[(current + 1)...].filter(isUserAdded)
        let pendingSet = Set(pending)
        let rest = order.filter { $0 != playing && !pendingSet.contains($0) }
        return [playing] + pending + shuffle(rest)
    }

    /// Shuffle off: back to the original order, continuing from the playing song's place in it;
    /// the user-added songs still to play (in their play order) come right after the playing song.
    /// Returns the new play order (which is also the new original order).
    static func shuffleOff(order: [UUID], current: Int, original: [UUID],
                           isUserAdded: (UUID) -> Bool) -> [UUID] {
        guard order.indices.contains(current) else { return original }
        let playing = order[current]
        let pending = order[(current + 1)...].filter(isUserAdded)
        let pendingSet = Set(pending)
        var base = original.filter { !pendingSet.contains($0) }
        guard let at = base.firstIndex(of: playing) else { return [playing] + pending + base.filter { $0 != playing } }
        base.insert(contentsOf: pending, at: at + 1)
        return base
    }

    /// A shuffled list keeps its own songs before autoplay's similar ones (0.36.0); inside both
    /// parts the given order stays.
    static func listFirst(_ ids: [UUID], isAutoplay: (UUID) -> Bool) -> [UUID] {
        ids.filter { !isAutoplay($0) } + ids.filter(isAutoplay)
    }
}
