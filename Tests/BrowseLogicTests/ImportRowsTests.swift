import Foundation
import Testing
@testable import BrowseLogic

private func fixture(_ name: String) throws -> Data {
    let url = try #require(Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures"))
    return try Data(contentsOf: url)
}

/// Made-up rows in the shape of YouTube Music's answers (24 Dec 2026).
private func row(_ id: String?, _ title: String, _ details: String, type: String?, isGone: Bool = false) -> String {
    let runs = details.isEmpty ? "" : #"{"text":"\#(details)"}"#
    let watch = type.map {
        #""overlay":{"musicItemThumbnailOverlayRenderer":{"content":{"musicPlayButtonRenderer":{"playNavigationEndpoint":{"watchEndpoint":{"watchEndpointMusicSupportedConfigs":{"watchEndpointMusicConfig":{"musicVideoType":"MUSIC_VIDEO_TYPE_\#($0)"}}}}}}}},"#
    } ?? ""
    let policy = isGone ? #""musicItemRendererDisplayPolicy":"MUSIC_ITEM_RENDERER_DISPLAY_POLICY_GREY_OUT","# : ""
    let item = id.map { #""playlistItemData":{"videoId":"\#($0)"},"# } ?? ""
    return """
    {"musicResponsiveListItemRenderer":{\(watch)\(policy)\(item)"flexColumns":[
    {"musicResponsiveListItemFlexColumnRenderer":{"text":{"runs":[{"text":"\(title)"}]}}},
    {"musicResponsiveListItemFlexColumnRenderer":{"text":{"runs":[\(runs)]}}}]}}
    """
}

@Suite("Import: YouTube's rows")
struct ImportRowsTests {
    @Test func songsAndVideos() throws {
        let rows = [row("a1", "Long Way", "The Night Owls & Guest • Maps • 3:20", type: "ATV"),
                    row("a2", "Other", "Song • The Night Owls • 1:02:03", type: nil)].joined(separator: ",")
        let page = Data(#"{"contents":{"tabbedSearchResultsRenderer":{"contents":[\#(rows)]}}}"#.utf8)
        let songs = try BrowseParser.filteredSearch(page, isVideos: false)
        #expect(songs.map(\.track.artist) == ["The Night Owls & Guest", "The Night Owls"])
        #expect(songs.map(\.track.album) == ["Maps", nil])
        #expect(songs.map(\.track.duration) == ["3:20", "1:02:03"])
        #expect(songs.allSatisfy { $0.kind == .song && !$0.track.isVideo })

        let films = [row("v1", "Long Way (Official Video)", "Video • The Night Owls • 23M views • 3:40", type: "OMV"),
                     row("v2", "Long Way", "Somebody • 12 views • 3:41", type: "UGC"),
                     row("v3", "A talk", "Somebody • 1:41:00", type: "PODCAST_EPISODE")].joined(separator: ",")
        let videos = try BrowseParser.filteredSearch(Data(#"{"contents":[\#(films)]}"#.utf8), isVideos: true)
        #expect(videos.map(\.kind) == [.officialVideo, .video])
        #expect(videos.map(\.track.artist) == ["The Night Owls", "Somebody"])
        #expect(videos.allSatisfy { $0.track.isVideo && $0.track.album == nil })
    }

    @Test func noResultsAreNotARefusal() throws {
        #expect(try BrowseParser.filteredSearch(Data(#"{"contents":{"tabbedSearchResultsRenderer":{}}}"#.utf8), isVideos: false).isEmpty)
        #expect(throws: BrowseParseError.self) { try BrowseParser.filteredSearch(Data(#"{"responseContext":{}}"#.utf8), isVideos: false) }
    }

    @Test func removedSongsOfAPlaylist() throws {
        let rows = [row("a1", "Long Way", "The Night Owls", type: "ATV"), row("a2", "Film", "The Night Owls", type: "OMV"),
                    row("a3", "Gone", "Somebody", type: nil, isGone: true), row(nil, "Gone, too", "Somebody", type: nil, isGone: true),
                    #"{"continuationItemRenderer":{}}"#].joined(separator: ",")
        let more = Data(#"{"onResponseReceivedActions":[{"appendContinuationItemsAction":{"continuationItems":[\#(rows)]}}]}"#.utf8)
        let tracks = try BrowseParser.typedPlaylist(more)
        #expect(tracks.map(\.track.videoID) == ["a1", "a2", "a3", ""])
        #expect(tracks.map(\.isGone) == [false, false, true, true])
        #expect(tracks.map(\.track.isVideo) == [false, true, false, false])
        #expect(tracks[3].track.artist == "Somebody")
    }

    /// The same rows as the playlist page shows.
    @Test(arguments: ["playlist", "playlist-youtube", "playlist-more"]) func realPages(name: String) throws {
        let data = try fixture(name)
        let tracks = try name == "playlist-more" ? BrowseParser.playlistMore(data).tracks : BrowseParser.playlist(data).tracks
        #expect(!tracks.isEmpty)
        #expect(try BrowseParser.typedPlaylist(data).map(\.track.videoID) == tracks.map(\.videoID))
    }

    @Test func songsByTheirIDs() throws {
        func item(_ id: String, _ title: String, _ type: String, _ more: String = "") -> String {
            """
            {"content":{"playlistPanelVideoRenderer":{"videoId":"\(id)","title":{"runs":[{"text":"\(title)"}]},"longBylineText":{"runs":[{"text":"The Night Owls"},{"text":" • "},{"text":"Maps"}]},
            "lengthText":{"runs":[{"text":"3:20"}]},\(more)"navigationEndpoint":{"watchEndpoint":{"watchEndpointMusicSupportedConfigs":{"watchEndpointMusicConfig":{"musicVideoType":"MUSIC_VIDEO_TYPE_\(type)"}}}}}}}
            """
        }
        let items = [item("a1", "Long Way", "ATV"), item("a2", "Film", "UGC"), item("a3", "", "ATV", #""unplayableText":{"runs":[]},"#)]
        let songs = try BrowseParser.queuedTracks(Data(#"{"queueDatas":[\#(items.joined(separator: ","))]}"#.utf8))
        #expect(songs.keys.sorted() == ["a1", "a2"])
        #expect(songs["a1"]?.track.artist == "The Night Owls" && songs["a1"]?.track.duration == "3:20")
        #expect(songs["a1"]?.kind == .song && songs["a2"]?.kind == .video)
        #expect(try BrowseParser.queuedTracks(Data(#"{"queueDatas":[]}"#.utf8)).isEmpty)
        #expect(throws: BrowseParseError.self) { try BrowseParser.queuedTracks(Data("{}".utf8)) }
    }
}
