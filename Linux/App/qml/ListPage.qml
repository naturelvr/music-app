import QtQuick
import VelaWindow

/// An album or a playlist, on its cover's own colour.
Item {
    id: root
    /// "album" or "playlist"; the person's own: "mine", "liked", "likedby" (an artist's), "mix"
    required property string kind
    /// The page's own ID, or "song:" and a song's.
    required property string page
    required property var known
    readonly property string name: kind + ":" + page
    readonly property bool isAlbum: kind === "album"
    readonly property bool isOwn: !["album", "playlist"].includes(kind)
    /// The library changed; the same page came in again.
    property bool comesAgain: false
    property var info: ({ title: known.title ?? "", covers: known.covers ?? [], grid: known.grid, facts: [], songs: [] })
    property bool isLoading: true
    property bool isWhole: false
    property string problem: ""
    property var songs: []
    property color wash: kind === "liked" ? likedWash : "#00121416"
    /// The violet of its cover, as strong as the others.
    readonly property color likedWash: "#271b69"
    Behavior on wash { ColorAnimation { duration: 250 } }

    // MARK: The order

    property string order: ""
    property string wanted: ""
    /// What plays, as places in `songs`: in this order, also what the search leaves out.
    property var sorted: []
    onOrderChanged: put()
    onWantedChanged: put()

    function seconds(text) { return text.split(":").reduce((sum, part) => sum * 60 + Number(part), 0) }
    function put() {
        const all = songs.map((_, i) => i)
        if (order === "title") all.sort((a, b) => songs[a].title.localeCompare(songs[b].title))
        if (order === "length") all.sort((a, b) => seconds(songs[a].length) - seconds(songs[b].length))
        sorted = all
        rows.clear()
        add(0)
    }
    /// The rows from the place `from` on.
    function add(from) {
        const text = wanted.trim().toLowerCase(), has = song => (song.title + " " + song.artist).toLowerCase().includes(text)
        rows.append(sorted.slice(from).map((at, i) => ({ at: at, place: from + i })).filter(row => !text || has(songs[row.at])))
    }
    readonly property var ids: sorted.map(at => songs[at].id)
    function play(place, shuffles) { vela.playList(ids, place, shuffles) }
    function time() {
        const all = songs.reduce((sum, song) => sum + seconds(song.length), 0), hours = Math.floor(all / 3600), minutes = Math.floor(all / 60)
        return hours > 0 ? hours + " hr " + minutes % 60 + " min" : minutes + " min " + all % 60 + " sec"
    }
    readonly property string facts: {
        if (isLoading || problem) return ""
        const count = Math.max(info.count, songs.length)
        return [...info.facts, count + (count === 1 ? " track" : " tracks"), ...isWhole && count > 0 ? [time()] : []].join(" · ")
    }

    function ask() {
        problem = ""
        isLoading = true
        vela.open(kind, page)
    }
    Component.onCompleted: ask()
    Connections {
        target: Mine
        enabled: root.isOwn && root.kind !== "mix"
        function onLibraryCame() {
            root.comesAgain = true
            vela.open(root.kind, root.page)
        }
    }
    Connections {
        target: vela
        function onMessage(m) {
            if (m.name !== root.name) return
            switch (m.type) {
            case "page":
                // Another page with the same name asked for it.
                if (!root.isLoading && !root.comesAgain) return
                const stays = root.comesAgain && !root.isLoading, place = list.contentY
                root.comesAgain = false
                root.info = m
                if (!root.isLoading && m.songs.length === root.songs.length && m.songs.every((song, i) => song.id === root.songs[i].id)) return
                root.isWhole = m.whole
                root.sorted = []
                root.songs = m.songs
                root.isLoading = false
                root.problem = ""
                if (m.colour) root.wash = Qt.rgba(...m.colour, 1)
                root.put()
                // A song went or came: the page stays where it was.
                if (stays) {
                    list.forceLayout()
                    list.contentY = Math.max(list.originY, Math.min(place, list.originY + list.contentHeight - list.height))
                }
                break
            case "pageSongs": {
                if (root.isLoading) return
                const from = root.songs.length
                root.isWhole = m.whole
                root.songs = [...root.songs, ...m.songs]
                if (root.order) return root.put()
                root.sorted = root.songs.map((_, i) => i)
                root.add(from)
                break
            }
            case "pageColour":
                root.wash = Qt.rgba(...m.colour, 1)
                break
            case "pageFace":
                root.info = Object.assign({}, root.info, { face: m.face })
                break
            case "pageFailed":
                root.isLoading = false
                root.problem = m.text
                break
            }
        }
    }

    ListModel { id: rows }
    ListView {
        id: list
        anchors.fill: parent
        acceptedButtons: Qt.NoButton
        currentIndex: -1 // a current row would take the focus from the field
        boundsBehavior: Flickable.StopAtBounds
        Scroll { view: list }
        cacheBuffer: 640
        reuseItems: true
        model: rows

        // Both scroll with the page.
        Rectangle {
            parent: list.contentItem
            z: -2
            y: list.headerItem ? list.headerItem.y : 0
            width: list.width
            height: 440
            gradient: Gradient {
                GradientStop { position: 0; color: root.wash }
                GradientStop { position: 1; color: Qt.rgba(root.wash.r, root.wash.g, root.wash.b, 0) }
            }
        }
        Rectangle {
            parent: list.contentItem
            z: -1
            x: 24
            y: list.headerItem ? list.headerItem.y + list.headerItem.height - 4 : 0
            width: list.width - 48
            height: 8 + (rows.count ? rows.count * (root.isAlbum ? 44 : 64) : wait.visible ? wait.height : 0)
            visible: height > 8
            radius: 10
            color: "#0bffffff"
        }

        header: Item {
            width: list.width
            height: 256
            Collage { x: 24; y: 24; width: 140; height: 140; corner: 4; visible: root.isOwn; what: ({ kind: root.kind, covers: root.info.covers, grid: root.info.grid }) }
            Picture { x: 24; y: 24; width: 140; height: 140; corners: Qt.vector4d(4, 4, 4, 4); addresses: root.isOwn ? [] : root.info.covers ?? [] }
            PageTitle { x: 184; middle: 107; end: 137; width: parent.width - x - 24; text: root.info.title ?? "" }
            Row {
                x: 184
                y: 141
                height: 22
                Item {
                    width: 28
                    height: 22
                    visible: face.isReady
                    Picture { id: face; y: 1; width: 20; height: 20; corners: Qt.vector4d(10, 10, 10, 10); addresses: root.info.face ?? [] }
                }
                PageText {
                    height: 22
                    visible: text !== ""
                    text: root.info.artist ?? ""
                    size: 18
                    color: artistHover.hovered && enabled ? "white" : "#c4c4c4"
                    enabled: !!root.info.artistID
                    HoverHandler { id: artistHover }
                    MouseArea { anchors.fill: parent; anchors.leftMargin: face.isReady ? -28 : 0; onClicked: Pop.went("artist", root.info.artistID, { title: root.info.artist }) }
                }
                PageText { height: 22; text: (root.info.artist && root.facts ? " · " : "") + root.facts; size: 15; color: "#b5b5b5" }
            }
            Row {
                x: 24
                y: 180
                spacing: 8
                PageButton { enabled: root.songs.length > 0; width: 114; isMain: true; icon: "play"; size: 17; text: "Play all"; label: text; onClicked: root.play(0, 0) }
                PageButton { enabled: root.songs.length > 0; icon: "shuffle"; size: 20; label: "Shuffle"; onClicked: root.play(-1, 1) }
                PageButton {
                    visible: !root.isOwn && Mine.canChange
                    enabled: !!root.info.id
                    isOn: Pop.isKept(root.kind, root.info.id)
                    icon: isOn ? "check" : "plus"
                    size: isOn ? 15 : 19
                    label: Pop.keepText(root.kind, root.info.id)
                    onClicked: Pop.keep(root.kind, root.info.id)
                }
            }
            Row {
                x: parent.width - 24 - width
                y: 180
                spacing: 12
                Rectangle {
                    enabled: root.songs.length > 0
                    width: 220
                    height: 32
                    radius: 8
                    color: "#1cffffff"
                    PageIcon { x: 12; y: 8.5; name: "find"; size: 15 }
                    PageField {
                        id: field
                        x: 36
                        width: parent.width - 48
                        height: 32
                        size: 15
                        hint: ({ album: "Search in album", liked: "Search in Liked Songs", likedby: "Search in these songs" })[root.kind] ?? "Search in playlist"
                        onTyped: root.wanted = text
                        Keys.onEscapePressed: focus = false
                    }
                }
                PageButton { enabled: root.songs.length > 0; width: 156; icon: "plus"; size: 16; gap: 10; text: "Add to queue"; label: text; onClicked: vela.add(root.ids) }
                PageButton {
                    id: sort
                    enabled: root.songs.length > 0
                    icon: "sort"
                    label: "Sort"
                    onClicked: Pop.small(sort, [["Default", ""], ["By title (A–Z)", "title"], ["By duration", "length"]]
                        .map(([text, order]) => ({ text: text, run: () => root.order = order })), -128, 20, 160)
                }
                PageButton { id: more; enabled: root.songs.length > 0 || root.kind === "mine" && !root.isLoading && !root.problem; icon: "more"; size: 20; label: "More"; onClicked: Pop.page(more, root.kind, root.info.id, () => vela.add(root.ids)) }
            }
        }
        footer: Item { height: wait.visible ? wait.height + 28 : 28 }
        PageProblem {
            id: wait
            parent: list.contentItem
            x: 28
            y: list.headerItem ? list.headerItem.y + list.headerItem.height : 0
            isLow: root.isAlbum
            isLoading: root.isLoading
            problem: root.problem
            onAgain: root.ask()
        }
        delegate: Item {
            id: row
            required property int at
            // Rows that are kept for later may still have the place of a song that is gone.
            readonly property var song: root.songs[at] ?? { id: "", title: "", line: "", length: "", covers: [], explicit: false }
            required property int place
            width: list.width
            height: root.isAlbum ? 44 : 64
            PageRow {
                x: 28
                width: parent.width - 56
                under: "#14ffffff"
                edge: root.isAlbum ? 2 : 5
                number: root.isAlbum ? row.at + 1 : 0
                title: row.song.title
                line: row.song.line
                length: row.song.length
                covers: row.song.covers
                isExplicit: row.song.explicit
                isCurrent: row.song.id === Now.song
                isLiked: Mine.likes[row.song.id] ?? false
                canLike: Mine.canChange
                onLiked: Pop.like(row.song.id)
                onClicked: root.play(row.place, -1)
                onAsked: dots => Pop.song(dots, row.song, root.kind, root.kind === "mine" ? root.page : "")
            }
        }
    }
}
