import Foundation

/// A row with what kind of video it is: Import (0.49.0) has to tell songs, videos and removed ones apart.
struct TypedTrack: Equatable, Sendable {
    enum Kind: Equatable, Sendable { case song, officialVideo, video, episode }

    /// `videoID` is empty when the row has none.
    var track: BrowseTrack
    var kind: Kind
    /// Greyed out: YouTube Music doesn't have it any more.
    var isGone = false
}

extension BrowseParser {
    /// Search filtered to songs or to videos: "Artist • Album • 3:34", "Artist • 23M views • 3:34", with or
    /// without the kind in front.
    static func filteredSearch(_ data: Data, isVideos: Bool) throws -> [TypedTrack] {
        let root = try object(data)
        var rows: [Object] = []
        collect("musicResponsiveListItemRenderer", in: root, into: &rows)
        if rows.isEmpty {
            // No results still come as a results page. Anything else is a refusal.
            var pages: [Object] = []
            collect("tabbedSearchResultsRenderer", in: root, into: &pages)
            guard !pages.isEmpty else { throw BrowseParseError.unexpected(shape: shape(root)) }
        }
        return rows.compactMap { row in
            guard var track = Self.track(row) else { return nil }
            let details = runs(at(row, "flexColumns", 1, "musicResponsiveListItemFlexColumnRenderer", "text"))
            var parts = splitParts(details)
            if ["Song", "Video"].contains(parts.first) { parts.removeFirst() }
            if let length = parts.last, isDuration(length) {
                track.duration = length
                parts.removeLast()
            }
            track.artist = parts.first ?? ""
            track.artistID = browseID(details.first(where: isArtistRun)?["navigationEndpoint"])
            let albumRun = details.first { pageType($0["navigationEndpoint"]) == "MUSIC_PAGE_TYPE_ALBUM" }
            track.album = isVideos || parts.count < 2 ? nil : parts[1]
            track.albumID = browseID(albumRun?["navigationEndpoint"])
            let kind = Self.kind(of: row)
            guard kind != .episode else { return nil }
            track.isVideo = isVideos
            return TypedTrack(track: track, kind: !isVideos ? .song : kind == .officialVideo ? .officialVideo : .video)
        }
    }

    /// A page of a playlist, with the greyed-out rows.
    static func typedPlaylist(_ data: Data) throws -> [TypedTrack] {
        try playlistItems(try object(data)).compactMap { item in
            guard let row = dict(item, "musicResponsiveListItemRenderer") else { return nil }
            let isGone = string(row, "musicItemRendererDisplayPolicy") == "MUSIC_ITEM_RENDERER_DISPLAY_POLICY_GREY_OUT"
            var track = Self.track(row)
            if track == nil, isGone {
                let columns = list(row, "flexColumns").map { text(at($0, "musicResponsiveListItemFlexColumnRenderer", "text")) }
                if let title = columns.first, !title.isEmpty {
                    track = BrowseTrack(videoID: "", title: title, artist: columns.count > 1 ? columns[1] : "")
                }
            }
            guard var track else { return nil }
            let kind = Self.kind(of: row)
            track.isVideo = kind != .song
            return TypedTrack(track: track, kind: kind, isGone: isGone)
        }
    }

    /// `music/get_queue`: songs by their ids. Those that are gone or private are left out.
    static func queuedTracks(_ data: Data) throws -> [String: TypedTrack] {
        let root = try object(data)
        var items: [Object] = []
        collect("playlistPanelVideoRenderer", in: root, into: &items)
        guard !items.isEmpty || root["queueDatas"] != nil else { throw BrowseParseError.unexpected(shape: shape(root)) }
        var found: [String: TypedTrack] = [:]
        for item in items where item["unplayableText"] == nil {
            guard let track = panelTrack(item), found[track.videoID] == nil else { continue }
            let kind = Self.kind(named: string(item, "navigationEndpoint", "watchEndpoint", "watchEndpointMusicSupportedConfigs",
                                          "watchEndpointMusicConfig", "musicVideoType"))
            found[track.videoID] = TypedTrack(track: track, kind: kind)
        }
        return found
    }

    private static func kind(of row: Object) -> TypedTrack.Kind {
        kind(named: string(row, "overlay", "musicItemThumbnailOverlayRenderer", "content", "musicPlayButtonRenderer",
                           "playNavigationEndpoint", "watchEndpoint", "watchEndpointMusicSupportedConfigs",
                           "watchEndpointMusicConfig", "musicVideoType"))
    }

    private static func kind(named type: String?) -> TypedTrack.Kind {
        switch type {
        case nil, "MUSIC_VIDEO_TYPE_ATV": .song
        case "MUSIC_VIDEO_TYPE_OMV": .officialVideo
        case "MUSIC_VIDEO_TYPE_PODCAST_EPISODE": .episode
        default: .video
        }
    }
}
