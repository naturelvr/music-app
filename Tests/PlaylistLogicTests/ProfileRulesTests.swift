import Foundation
import Testing
@testable import PlaylistLogic

@Suite("Own name and first start")
struct ProfileRulesTests {
    @Test func names() {
        #expect(ProfileRules.cleaned("  Mara \n  Lind ") == "Mara Lind")
        #expect(ProfileRules.cleaned("   ") == nil)
        #expect(ProfileRules.cleaned("") == nil)
        #expect(ProfileRules.cleaned(String(repeating: "a", count: 80))?.count == ProfileRules.maxNameLength)
        // Cut at a space: none is left at the end.
        #expect(ProfileRules.cleaned(String(repeating: "a", count: ProfileRules.maxNameLength - 1) + " b")
            == String(repeating: "a", count: ProfileRules.maxNameLength - 1))
    }

    @Test func initials() {
        #expect(ProfileRules.initial("mara") == "M")
        #expect(ProfileRules.initial(" élise") == "É")
        #expect(ProfileRules.initial("ќирил") == "Ќ")
        #expect(ProfileRules.initial("👩‍🎤 Mara") == "👩‍🎤")
        #expect(ProfileRules.initial(nil) == nil)
        #expect(ProfileRules.initial("  ") == nil)
    }

    @Test func firstStartOnlyOnce() {
        #expect(FirstStartRules.decide(stage: nil, isLoaded: true, isEmpty: true) == .show)
        // Closed on the way: again, also when something was picked by then.
        #expect(FirstStartRules.decide(stage: .started, isLoaded: true, isEmpty: true) == .show)
        #expect(FirstStartRules.decide(stage: .started, isLoaded: true, isEmpty: false) == .show)
        #expect(FirstStartRules.decide(stage: .done, isLoaded: true, isEmpty: true) == .pass)
        #expect(FirstStartRules.decide(stage: .done, isLoaded: true, isEmpty: false) == .pass)
    }

    @Test func phonesWithMusicNeverSeeIt() {
        #expect(FirstStartRules.decide(stage: nil, isLoaded: true, isEmpty: false) == .adopt)
    }

    /// Opened before the phone was unlocked: empty lists mean nothing yet.
    @Test func waitsForTheFiles() {
        for stage in [nil, FirstStartRules.Stage.started, .done] {
            #expect(FirstStartRules.decide(stage: stage, isLoaded: false, isEmpty: true) == .wait)
        }
    }
}

@Suite("Home: Start with these")
struct StartSongsTests {
    /// "lana/3" is a song of the artist "lana".
    private func song(_ key: String, id: String? = nil) -> MixSong {
        MixSong(id: id ?? key, title: key, key: key, artistKey: String(key.prefix { $0 != "/" }))
    }

    private func mix(_ artist: String, _ songs: String...) -> StartSongs.Source {
        .init(artistKey: artist, songs: songs.map { song($0) })
    }

    @Test func oneArtistAfterTheOther() {
        let mixes = [mix("a", "a/1", "x/1", "a/2", "a/3"), mix("b", "y/1", "b/1", "b/2"), mix("c", "c/1")]
        #expect(StartSongs.pick(mixes) == ["a/1", "b/1", "c/1", "a/2", "b/2"])
    }

    @Test func fewerWhenThereAreFewer() {
        #expect(StartSongs.pick([mix("a", "a/1", "x/1")]) == ["a/1"])
        #expect(StartSongs.pick([mix("a", "x/1")]).isEmpty)
        #expect(StartSongs.pick([]).isEmpty)
    }

    @Test func copiesCountOnce() {
        let copies = StartSongs.Source(artistKey: "a", songs: [song("a/1"), song("a/1", id: "copy"), song("a/2")])
        #expect(StartSongs.pick([copies]) == ["a/1", "a/2"])
    }
}
