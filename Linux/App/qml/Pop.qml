pragma Singleton
import QtQuick
import VelaWindow

/// Opens the menus of the window (`PopMenu`, `SmallMenu`) and its pages.
QtObject {
    id: root
    signal asked(var items, real x, real y, bool isAbove, real width)
    signal askedSmall(var items, real x, real y, real width)
    /// Open an artist, album or playlist. `known`: what is known of it already, { title, covers }.
    signal went(string kind, string id, var known)
    property var waiting: null
    property bool waitsBelow: false

    /// `items`: { icon, ratio, text, isChecked, isRed, run }
    function menu(items, x, y, width) { asked(items, x, y, false, width) }

    /// `width` 0: as wide as its words. The place is told from the middle of `button`.
    function small(button, items, right, down, width) {
        const at = button.mapToItem(null, button.width / 2, button.height / 2)
        askedSmall(items, at.x + right, at.y + down, width)
    }
    /// `page`: the kind of page it is on; what leads there is left out.
    function song(button, song, page) {
        small(button, songItems(song, page), -120, 14, 0)
    }
    function songItems(song, page) {
        return [
            { icon: "add", text: "Add to queue", run: () => vela.add([song.id]) },
            { icon: "share", text: "Copy link", run: () => vela.copyLink("song", song.id) },
            ...page === "album" ? [] : [{ icon: "album", text: "Go to album", run: () => went("album", song.album || "song:" + song.id, {}) }],
            ...page === "artist" ? [] : [{ icon: "artist", text: "Go to artist", run: () => went("artist", song.by || "song:" + song.id, {}) }]
        ]
    }
    function page(button, kind, id, add) { small(button, pageItems(kind, id, add), -106, 20, 160) }
    /// The person's own lists have no address.
    function pageItems(kind, id, add) {
        const isOwn = ["mine", "liked", "likedby", "mix"].includes(kind)
        return [{ icon: "add", text: "Add to queue", run: add ?? (() => vela.addPage(kind, id)) },
                ...isOwn ? [] : [{ icon: "share", text: "Copy link", run: () => vela.copyLink(kind, id) }]]
    }

    /// The right button on a cover: the menu comes where it was pressed.
    function songAt(item, point, song) {
        const at = item.mapToItem(null, point.x, point.y)
        askedSmall(songItems(song, ""), at.x, at.y, 0)
    }
    function pageAt(item, point, kind, id) {
        const at = item.mapToItem(null, point.x, point.y)
        askedSmall(pageItems(kind, id), at.x, at.y, 160)
    }

    /// The laptop's outputs, above the button, or below it.
    function outputs(button, shift, isBelow) {
        const at = button.mapToItem(null, 0, button.height)
        waiting = Qt.point(at.x + shift, isBelow ? at.y + 12 : at.y - 50)
        waitsBelow = isBelow ?? false
        vela.outputs()
    }
    property Connections answer: Connections {
        target: Now
        function onOutputsCame(outputs) {
            if (!root.waiting) return
            const kinds = { automatic: ["output", 1.017], laptop: ["laptop", 1.773], headphones: ["headphones", 0.96], speaker: ["speaker", 0.741] }
            root.asked(outputs.map(o => ({ icon: kinds[o.kind][0], ratio: kinds[o.kind][1], text: o.text, isChecked: o.chosen, run: () => vela.output(o.name) })),
                       root.waiting.x, root.waiting.y, !root.waitsBelow, 250)
            root.waiting = null
        }
    }
}
