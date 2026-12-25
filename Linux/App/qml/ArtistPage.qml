import QtQuick
import VelaWindow

/// An artist: the photo, the songs played most, albums, singles, and the text about them.
Item {
    id: root
    required property string page
    required property var known
    readonly property string name: "artist:" + page
    property var info: ({ title: known.title ?? "" })
    property bool isLoading: true
    property string problem: ""
    property var songs: []
    property var albums: []
    property var singles: []
    property bool showsAll: false
    readonly property bool isTall: Window.width > 1400
    readonly property int few: 5

    function play(place, shuffles) { vela.playList(songs.map(song => song.id), place, shuffles) }
    function put() {
        const shown = songs.slice(0, showsAll ? songs.length : few)
        let same = 0
        while (same < shown.length && same < rows.count && rows.get(same).key === shown[same].id) same += 1
        if (rows.count > same) rows.remove(same, rows.count - same)
        rows.append(shown.slice(same).map((song, i) => ({ key: song.id, place: same + i })))
    }
    onShowsAllChanged: put()

    function ask() {
        problem = ""
        isLoading = true
        vela.open("artist", page)
    }
    Component.onCompleted: ask()
    Connections {
        target: vela
        function onMessage(m) {
            if (m.name !== root.name) return
            switch (m.type) {
            case "page":
                if (!root.isLoading) return
                root.info = m
                root.songs = m.songs
                root.albums = m.albums
                root.singles = m.singles
                root.isLoading = false
                root.problem = ""
                root.put()
                break
            case "pageLiked":
                root.info = Object.assign({}, root.info, { liked: m.liked })
                break
            case "pageSongs":
                root.songs = m.songs
                root.put()
                break
            case "pageReleases":
                if (m.group === "albums") root.albums = [...root.albums, ...m.items]
                else root.singles = [...root.singles, ...m.items]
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
        boundsBehavior: Flickable.StopAtBounds
        Scroll { view: list }
        cacheBuffer: 1200
        model: rows
        currentIndex: -1

        header: Item {
            id: head
            readonly property real block: root.isTall ? 480 : 320
            width: list.width
            height: block + likedPart + (songsTitle.visible ? 83 : 24)
            /// "You liked" stands between the photo and the songs.
            readonly property real likedPart: root.info.liked > 0 ? 74 : 0
            Picture {
                id: photo
                width: parent.width
                height: root.isTall ? 500 : 340
                anchor: Qt.vector2d(0.5, root.isTall ? 0.08 : 0.2)
                addresses: root.info.photo ?? []
                opacity: isReady ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: 200 } }
            }
            Rectangle {
                anchors.fill: photo
                visible: photo.visible
                gradient: Gradient {
                    GradientStop { position: 0.34; color: "#00121416" }
                    GradientStop { position: 0.62; color: "#66121416" }
                    GradientStop { position: 0.86; color: "#d9121416" }
                    GradientStop { position: 1; color: "#121416" }
                }
            }
            PageTitle { x: 24; middle: head.block - 101; end: head.block - 72; tight: -1.9; width: parent.width - 48; text: root.info.title ?? "" }
            PageText { x: 24; y: head.block - 69; height: 22; visible: !!root.info.listeners; text: root.info.listeners + " monthly listeners"; size: 18; color: "#b8ffffff" }
            Row {
                x: 24
                y: head.block - 32
                spacing: 8
                PageButton { width: 96; isMain: true; icon: "play"; size: 17; text: "Play"; label: text; enabled: root.songs.length > 0; onClicked: root.play(0, 0) }
                PageButton { icon: "shuffle"; size: 20; label: "Shuffle"; enabled: root.songs.length > 0; onClicked: root.play(-1, 1) }
                PageButton {
                    readonly property bool isIn: Pop.isKept("artist", root.info.id)
                    visible: Mine.canChange
                    enabled: !!root.info.id
                    width: words + 32
                    text: isIn ? "Following" : "Follow"
                    label: isIn ? "Unfollow" : "Follow"
                    onClicked: Pop.keep("artist", root.info.id)
                }
                PageButton { icon: "share"; label: "Copy link"; enabled: !!root.info.id; onClicked: vela.copyLink("artist", root.info.id) }
            }
            Item {
                x: 16
                y: head.block + 34
                width: parent.width - 32
                height: 64
                visible: head.likedPart > 0
                PageRow {
                    width: parent.width
                    hasDots: false
                    isRound: true
                    title: "You liked"
                    line: root.info.liked + (root.info.liked === 1 ? " song" : " songs")
                    covers: root.info.face ?? []
                    onClicked: Pop.went("likedby", root.info.id, { title: root.info.title, covers: root.info.face })
                }
                Rectangle {
                    x: 38
                    y: 38
                    width: 22
                    height: 22
                    radius: 11
                    color: "#121416"
                    Rectangle { anchors.centerIn: parent; width: 18; height: 18; radius: 9; color: Chosen.accent }
                    Icon { name: "starfill"; size: 10; ratio: 1.05; anchors.centerIn: parent; colour: "#0b0c0d" }
                }
            }
            PageText { id: songsTitle; x: 24; y: head.block + head.likedPart + 50; height: 28; visible: root.isLoading || root.songs.length > 0; text: "Popular Songs"; size: 22; weight: 500 }
            PageText {
                x: parent.width - 24 - width
                y: head.block + head.likedPart + 50
                height: 28
                visible: root.songs.length > root.few
                text: root.showsAll ? "Show less" : "Show all"
                size: 13
                weight: 500
                color: allHover.hovered ? "white" : "#d0d0d0"
                Accessible.role: Accessible.Button
                Accessible.name: text
                HoverHandler { id: allHover }
                MouseArea { cursorShape: Qt.PointingHandCursor; anchors.fill: parent; anchors.margins: -4; onClicked: root.showsAll = !root.showsAll }
            }
        }
        delegate: Item {
            id: row
            required property int place
            readonly property var song: root.songs[place]
            width: list.width
            height: 64
            PageRow {
                x: 16
                width: parent.width - 32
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
                onAsked: dots => Pop.song(dots, row.song, "artist")
            }
        }
        footer: Column {
            width: list.width
            PageProblem { x: 16; isLoading: root.isLoading; problem: root.problem; onAgain: root.ask() }
            Shelf { width: parent.width; visible: root.albums.length > 0; title: "Albums"; items: root.albums; onNeared: vela.more(root.info.id, "albums") }
            Shelf { width: parent.width; visible: root.singles.length > 0; title: "Singles"; items: root.singles; onNeared: vela.more(root.info.id, "singles") }
            Item {
                width: parent.width
                height: 44 + card.height + 24
                visible: !!root.info.about
                PageText { x: 24; y: 2; height: 28; text: "About"; size: 22; weight: 500 }
                Rectangle {
                    id: card
                    x: 24
                    y: 44
                    width: parent.width - 48
                    height: Math.max(220, about.y + about.height + 20)
                    radius: 10
                    color: "#1c1e21"
                    Picture { width: 320; height: parent.height; corners: Qt.vector4d(10, 0, 0, 10); anchor: Qt.vector2d(0.5, 0.2); addresses: root.info.photo ?? [] }
                    PageText { x: 344; y: 20; height: 20; text: root.info.listeners ? root.info.listeners + " monthly listeners" : ""; size: 15; color: "#a3a3a3" }
                    PageText {
                        id: about
                        x: 344
                        y: root.info.listeners ? 48 : 20
                        width: parent.width - x - 24
                        wrapMode: Text.Wrap
                        lineHeightMode: Text.FixedHeight
                        lineHeight: 21
                        text: root.info.about ?? ""
                        size: 14
                        color: "#d4d4d4"
                    }
                }
            }
            Item { width: 1; height: root.info.about ? 0 : 24 }
        }
    }
}
