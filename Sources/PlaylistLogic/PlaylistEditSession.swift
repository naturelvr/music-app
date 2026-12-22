import Foundation

/// Phase 5 build 4 (0.20.0, approved demo `design/phase5/EditMenusDemo.html`): editing one of my
/// playlists, its view-only sort, Name & details, and the "..." menus of the pages. Pure; tested on
/// Ubuntu.

/// The Edit playlist sheet's working copy: the order (video ids), Select mode and its selection.
/// Nothing is saved until Save; `changed` compares with the order the sheet opened with, so moving a
/// song and moving it back turns Save off again.
struct PlaylistEditSession: Equatable, Sendable {
    enum Mode: Equatable, Sendable {
        /// Minus circles and handles; bottom: "Select".
        case edit
        /// Circles; bottom: X, Move, Remove.
        case select
        /// Bottom: back, To top, To bottom.
        case move
    }

    let original: [String]
    private(set) var order: [String]
    private(set) var mode: Mode = .edit
    private(set) var selected: Set<String> = []

    init(order: [String]) {
        original = order
        self.order = order
    }

    var changed: Bool { order != original }
    var selectedCount: Int { selected.count }

    /// Title: "Edit playlist", "Select items", "N selected".
    enum Title: Equatable, Sendable { case edit, selectItems, selected(Int) }
    var title: Title {
        switch mode {
        case .edit: .edit
        case .select, .move: selected.isEmpty ? .selectItems : .selected(selected.count)
        }
    }

    /// Move and Remove are greyed until a row is selected.
    var actionsEnabled: Bool { !selected.isEmpty }

    /// Minus circle (Edit mode).
    mutating func remove(_ id: String) {
        order.removeAll { $0 == id }
        selected.remove(id)
    }

    /// Dragged by the handle: `id` lands at `index` of the list as it is after the drag.
    mutating func move(_ id: String, to index: Int) {
        guard let from = order.firstIndex(of: id) else { return }
        order.remove(at: from)
        order.insert(id, at: min(max(index, 0), order.count))
    }

    mutating func startSelecting() {
        mode = .select
        selected = []
    }

    /// X: back to Edit mode, selection cleared.
    mutating func stopSelecting() {
        mode = .edit
        selected = []
    }

    /// A row tap in Select or Move mode.
    mutating func toggle(_ id: String) {
        guard mode != .edit, order.contains(id) else { return }
        if selected.contains(id) { selected.remove(id) } else { selected.insert(id) }
    }

    mutating func showMove() {
        guard mode == .select, actionsEnabled else { return }
        mode = .move
    }

    /// "<" in Move mode.
    mutating func backFromMove() {
        guard mode == .move else { return }
        mode = .select
    }

    mutating func removeSelected() {
        guard actionsEnabled else { return }
        order.removeAll { selected.contains($0) }
        selected = []
    }

    /// To top / To bottom: the selected songs keep their order among themselves; back to Select
    /// mode with the selection kept (the demo).
    mutating func moveSelected(toTop: Bool) {
        guard actionsEnabled else { return }
        let picked = order.filter { selected.contains($0) }
        let rest = order.filter { !selected.contains($0) }
        order = toTop ? picked + rest : rest + picked
        mode = .select
    }
}

/// The Sort menus' orders. View-only: the playlist keeps its own order; Custom order shows it.
enum PlaylistSort: String, CaseIterable, Sendable {
    case custom, title, artist, album, recentlyAdded

    /// Recently added needs dates (my playlists have them; YouTube playlists do not).
    static func options(hasAddedDates: Bool) -> [PlaylistSort] {
        hasAddedDates ? allCases : allCases.filter { $0 != .recentlyAdded }
    }

    /// Liked songs: newest liked first is their own order.
    static let likedOptions: [PlaylistSort] = [.recentlyAdded, .title, .artist, .album]
    /// Your Library (0.25.0).
    static let libraryOptions: [PlaylistSort] = [.recentlyAdded, .title]

    static let likedKey = storageKey("liked")
    static let libraryKey = storageKey("library")

    /// The UserDefaults key of a playlist's sort (remembered per playlist).
    static func storageKey(_ playlistKey: String) -> String { "playlistSort." + playlistKey }

    /// `list` in this order. Text is compared case and accent insensitive; equal values keep the
    /// playlist's order. Recently added: newest first; songs without a date keep their place after
    /// the dated ones.
    func apply<T>(_ list: [T], title: (T) -> String, artist: (T) -> String, album: (T) -> String,
                  added: (T) -> Date?) -> [T] {
        let indexed = Array(list.enumerated())
        func text(_ key: (T) -> String) -> [T] {
            indexed.sorted { a, b in
                let order = Self.compare(key(a.element), key(b.element))
                return order == .orderedSame ? a.offset < b.offset : order == .orderedAscending
            }.map(\.element)
        }
        switch self {
        case .custom: return list
        case .title: return text(title)
        case .artist: return text(artist)
        case .album: return text(album)
        case .recentlyAdded:
            return indexed.sorted { a, b in
                switch (added(a.element), added(b.element)) {
                case let (x?, y?): return x != y ? x > y : a.offset < b.offset
                case (_?, nil): return true
                case (nil, _?): return false
                case (nil, nil): return a.offset < b.offset
                }
            }.map(\.element)
        }
    }

    /// Empty text goes last (a song with no album).
    static func compare(_ a: String, _ b: String) -> ComparisonResult {
        let x = a.trimmingCharacters(in: .whitespaces)
        let y = b.trimmingCharacters(in: .whitespaces)
        if x.isEmpty != y.isEmpty { return x.isEmpty ? .orderedDescending : .orderedAscending }
        return x.compare(y, options: [.caseInsensitive, .diacriticInsensitive, .numeric])
    }
}

/// Name & details sheet.
enum PlaylistDetailsLogic {
    /// What is saved: the name trimmed; the description trimmed (empty = none).
    static func cleaned(name: String, description: String) -> (name: String, description: String?) {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let d = description.trimmingCharacters(in: .whitespacesAndNewlines)
        return (n, d.isEmpty ? nil : d)
    }

    /// Save lights up when something changed and the name is not empty.
    static func canSave(name: String, description: String, coverChanged: Bool, savedName: String,
                        savedDescription: String?) -> Bool {
        let c = cleaned(name: name, description: description)
        guard !c.name.isEmpty else { return false }
        return coverChanged || c.name != savedName || c.description != savedDescription
    }

    /// The board's name field holds at most this many characters (Spotify allows 100).
    static let maxNameLength = 100
    static let maxDescriptionLength = 300
}
