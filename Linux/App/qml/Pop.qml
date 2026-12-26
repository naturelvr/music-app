pragma Singleton
import QtQuick
import VelaWindow

/// Opens the menus of the window (`PopMenu`, `SmallMenu`) and its pages.
QtObject {
    id: root
    signal asked(var items, real x, real y, bool isAbove, real width)
    signal askedSmall(var items, real x, real y, real width, bool endsThere)
    /// Open an artist, album or playlist. `known`: what is known of it already, { title, covers }.
    /// "Pick artists" on an empty Home.
    signal artistsAsked
    signal went(string kind, string id, var known)
    /// The person's own playlist: its songs, its name and photo, or away with it.
    signal edited(string id)
    signal detailed(string id)
    signal deleted(string id)
    /// Name a new playlist in the library. `song`: goes into it, or "".
    signal named(string song)
    /// Asks before something that can't be taken back. `run`: what "yes" does.
    signal asks(string title, string text, string yes, string no, var run)
    /// "Which one is it?" for a row of an import.
    signal whichAsked(var row)
    /// Settings > Import music.
    signal importAsked
    property var waiting: null
    property bool waitsBelow: false

    /// `items`: { icon, ratio, text, isChecked, isRed, run }
    function menu(items, x, y, width) { asked(items, x, y, false, width) }

    /// `width` 0: as wide as its words. The place is told from the middle of `button`.
    function small(button, items, right, down, width, endsThere) {
        const at = button.mapToItem(null, button.width / 2, button.height / 2)
        askedSmall(items, at.x + right, at.y + down, width, endsThere ?? false)
    }
    /// `page`: the kind of page it is on; what leads there is left out. `list`: the ID of the person's playlist it is in.
    function song(button, song, page, list) {
        small(button, songItems(song, page, list), Mine.canChange ? -170 : -120, 14, 0)
    }
    /// The song that plays, above its three dots: the iPhone's menu, without what the player has itself.
    function playing(button) {
        const items = songItems({ id: Now.song }, "playing")
        // It stops the laptop's own sound only.
        if (!Now.isAway) items.push({ icon: "timer", text: Now.sleepText ? "Sleep timer: " + Now.sleepText : "Sleep timer", more: sleeps })
        small(button, items, -110, -28 - items.length * 31, 0)
    }
    function sleeps() {
        const row = (choice, text) => ({ icon: Now.sleep === choice ? "check" : "", size: 12, text: text, run: () => vela.sleep(choice) })
        return [...[5, 10, 15, 30, 45].map(minutes => row(minutes, minutes + " minutes")), row(60, "1 hour"), row(-1, "End of track"),
                ...Now.sleep ? [row(0, "Turn off timer")].map(off => Object.assign(off, { icon: "" })) : []]
    }
    function like(id) { vela.change("song", id, Mine.likes[id] ? "false" : "true") }
    function playlists(id) {
        return [{ icon: "plus", text: "New playlist", run: () => named(id) },
                ...Mine.lists.map(list => {
                    const isIn = list.songs.includes(id)
                    return { icon: isIn ? "check" : "", size: 12, text: list.name, run: () => vela.change("put", list.id, isIn ? "false" : "true", id) }
                })]
    }
    function songItems(song, page, list) {
        const isLiked = Mine.likes[song.id] ?? false
        return [
            ...page === "playing" ? [] : [{ icon: "add", text: "Add to queue", run: () => vela.add([song.id]) }],
            ...Mine.canChange && page !== "playing" ? [{ icon: isLiked ? "starfill" : "star", text: isLiked ? "Remove from Liked Songs" : "Add to Liked Songs", run: () => like(song.id) }] : [],
            ...Mine.canChange ? [{ icon: "plus", text: "Add to playlist", more: () => playlists(song.id) }] : [],
            { icon: "share", text: "Copy link", run: () => vela.copyLink("song", song.id) },
            ...page === "album" ? [] : [{ icon: "album", text: "Go to album", run: () => went("album", song.album || "song:" + song.id, {}) }],
            ...page === "artist" ? [] : [{ icon: "artist", text: "Go to artist", run: () => went("artist", song.by || "song:" + song.id, {}) }],
            ...list && Mine.canChange ? [{ icon: "cross", text: "Remove from this playlist", run: () => vela.change("put", list, "false", song.id) }] : []
        ]
    }
    function page(button, kind, id, add) {
        if (Mine.canChange) small(button, pageItems(kind, id, add), 24, 20, 0, true)
        else small(button, pageItems(kind, id, add), -106, 20, 160)
    }
    function isKept(kind, id) { return Mine.kept[kind + ":" + id] ?? false }
    function keep(kind, id) { vela.change(kind, id, isKept(kind, id) ? "false" : "true") }
    function keepText(kind, id) {
        if (kind === "artist") return isKept(kind, id) ? "Unfollow" : "Follow"
        return isKept(kind, id) ? "Remove from Your Library" : "Add to Your Library"
    }
    /// The person's own lists have no address.
    function pageItems(kind, id, add) {
        const isOwn = ["mine", "liked", "likedby", "mix"].includes(kind)
        return [...isOwn || !Mine.canChange ? [] : [{ icon: kind === "artist" ? "artist" : "keep", text: keepText(kind, id), run: () => keep(kind, id) }],
                { icon: "add", text: "Add to queue", run: add ?? (() => vela.addPage(kind, id)) },
                ...kind === "mine" && Mine.canChange ? [{ icon: "list", text: "Edit playlist", run: () => edited(id) },
                                                        { icon: "info", text: "Name & details", run: () => detailed(id) },
                                                        { icon: "cross", text: "Delete playlist", run: () => deleted(id) }] : [],
                ...isOwn ? [] : [{ icon: "share", text: "Copy link", run: () => vela.copyLink(kind, id) }]]
    }

    /// The right button on a cover: the menu comes where it was pressed.
    function songAt(item, point, song) {
        const at = item.mapToItem(null, point.x, point.y)
        askedSmall(songItems(song, ""), at.x, at.y, 0, false)
    }
    function pageAt(item, point, kind, id) {
        const at = item.mapToItem(null, point.x, point.y)
        askedSmall(pageItems(kind, id), at.x, at.y, Mine.canChange ? 0 : 160, false)
    }

    /// The laptop's outputs and the person's other devices, above the button, or below it.
    function outputs(button, shift, isBelow) {
        const at = button.mapToItem(null, 0, button.height)
        waiting = Qt.point(at.x + shift, isBelow ? at.y + 12 : at.y - 50)
        waitsBelow = isBelow ?? false
        vela.outputs()
        vela.prepare()
    }
    property Connections answer: Connections {
        target: Now
        function onOutputsCame(outputs, devices) {
            if (!root.waiting) return
            const kinds = { automatic: ["output", 1.017], laptop: ["laptop", 1.773], headphones: ["headphones", 0.96], speaker: ["speaker", 0.741], phone: ["phone", 0.6] }
            const row = o => ({ icon: kinds[o.kind][0], ratio: kinds[o.kind][1], text: o.text, isChecked: o.chosen, run: () => vela.output(o.name) })
            root.asked([...outputs.map(row), ...devices.length ? [null] : [], ...devices.map(row)],
                       root.waiting.x, root.waiting.y, !root.waitsBelow, 250)
            root.waiting = null
        }
    }
}
