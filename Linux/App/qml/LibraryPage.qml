import QtQuick
import VelaWindow

/// Your Library: Liked Songs, then playlists, artists and albums, as covers or as a list.
GridView {
    id: root
    readonly property bool isGrid: Chosen.libraryIsGrid
    readonly property real least: Window.width > 1400 ? 184 : 160
    readonly property int across: isGrid ? Math.max(1, Math.floor((width - 48 + 16) / (least + 16))) : 1
    readonly property real side: (width - 48 - (across - 1) * 16) / across
    readonly property var things: {
        const items = [...Mine.items]
        if (Chosen.libraryByTitle) items.sort((a, b) => a.title.localeCompare(b.title))
        else items.sort((a, b) => b.added - a.added)
        return [...isEmpty ? [] : [{ kind: "liked", id: "", title: "Liked Songs", line: "Playlist" }], ...isNaming ? [{ kind: "new", id: "", title: "", line: "" }] : [], ...items]
    }

    readonly property bool isEmpty: Mine.items.length === 0 && Mine.likeCount === 0 && !isNaming
    EmptyBlock {
        parent: root.parent
        y: 60 + 170
        visible: root.isEmpty && root.visible
        title: "Nothing saved yet"
        text: "Songs you like, playlists you make and everything you import are kept here."
        button: Mine.canChange ? "Import music" : ""
        onClicked: Pop.importAsked()
    }

    // MARK: A new playlist: its name is typed right here

    property bool isNaming: false
    /// Goes into it, or "".
    property string song: ""
    function name(song) {
        if (!Mine.canChange) return
        root.song = song
        isNaming = true
        contentY = originY
        field.text = Mine.newName
        field.forceActiveFocus()
        field.selectAll()
    }
    onVisibleChanged: if (!visible) isNaming = false
    Connections { target: vela; enabled: root.visible; function onMessage(m) { if (m.type === "made") Pop.went("mine", m.id, { title: m.title }) } }
    Rectangle {
        // Not in the grid: that takes the focus away when something in the library changes meanwhile.
        parent: root.parent
        visible: root.isNaming
        x: (root.isGrid ? 1 % root.across * root.cellWidth : 88) - root.contentX
        y: -root.contentY + (root.isGrid ? Math.floor(1 / root.across) * root.cellHeight + Math.round(root.side) + 6 : root.cellHeight + 20)
        width: root.isGrid ? root.side : root.cellWidth - 88 - 16
        height: 32
        radius: 8
        color: "#1fffffff"
        PageField {
            id: field
            x: 9
            width: parent.width - 18
            height: 32
            hint: ""
            color: "#f4f6f7"
            font.family: look.text
            font.pixelSize: 16
            maximumLength: 200
            Accessible.name: "Name of the new playlist"
            // A press next to it.
            onFocusChanged: if (!focus) root.isNaming = false
            Keys.onEscapePressed: focus = false
            Keys.onReturnPressed: make()
            Keys.onEnterPressed: make()
            function make() {
                vela.change("new", root.song, text)
                focus = false
            }
        }
    }
    function open(thing) { Pop.went(thing.kind, thing.id, thing) }

    leftMargin: isGrid ? 24 : 12
    // Another margin alone doesn't move what is there.
    onLeftMarginChanged: contentX = -leftMargin
    cellWidth: isGrid ? side + 16 - 0.01 : width - 24
    cellHeight: isGrid ? Math.round(side) + 9 + 20 + 19 + 26 : 72
    acceptedButtons: Qt.NoButton
    boundsBehavior: Flickable.StopAtBounds
    currentIndex: -1
    cacheBuffer: 800
    model: things
    Scroll { view: root }

    header: Item {
        width: root.width
        height: root.isGrid ? 60 + 22 : 60 + 16
        Label { x: 24 - root.leftMargin; y: 22; height: 36; verticalAlignment: Text.AlignVCenter; text: "Your Library"; font.family: look.title; font.weight: Font.Bold; font.pixelSize: 30 }
        IconButton {
            id: options
            x: root.width - 18 - 40 - root.leftMargin - (create.visible ? 40 : 0)
            y: 20
            width: 40
            height: 40
            icon: "options"; size: 20; ratio: 1.699; label: "View and sort"; colour: "#f4f6f7"
            onClicked: {
                const at = mapToItem(null, 0, height)
                const row = (text, isChecked, name, value) => ({ icon: "", ratio: 1, text: text, isChecked: isChecked, run: () => vela.set(name, value) })
                Pop.menu([row("List", !root.isGrid, "libraryIsGrid", "false"), row("Grid", root.isGrid, "libraryIsGrid", "true"), null,
                          row("Recently added", !Chosen.libraryByTitle, "libraryByTitle", "false"), row("Title", Chosen.libraryByTitle, "libraryByTitle", "true")],
                         at.x - 150, at.y + 6, 190)
            }
        }
        IconButton {
            id: create
            visible: Mine.canChange
            x: root.width - 18 - 40 - root.leftMargin
            y: 20
            width: 40
            height: 40
            icon: "plus"; size: 18.2; ratio: 1; label: "New playlist"; colour: "#f4f6f7"
            onClicked: root.name("")
        }
    }
    footer: Item { width: 1; height: root.isGrid ? 4 : 30 }

    delegate: Item {
        id: item
        required property var modelData
        enabled: modelData.kind !== "new"
        width: root.isGrid ? root.side : root.cellWidth
        height: root.cellHeight
        Accessible.role: Accessible.Button
        Accessible.name: modelData.title + ", " + modelData.line
        Accessible.onPressAction: root.open(modelData)
        Rectangle { anchors.fill: parent; radius: 12; color: "#14ffffff"; visible: !root.isGrid && hover.hovered }
        Collage {
            id: cover
            x: root.isGrid ? 0 : 12
            y: root.isGrid ? 0 : 4
            width: root.isGrid ? Math.round(root.side) : 64
            height: width
            corner: root.isGrid ? 10 : 6
            what: item.modelData
        }
        Label {
            x: root.isGrid ? 0 : 88
            y: root.isGrid ? cover.height + 9 : 14
            width: parent.width - x - (root.isGrid ? 0 : 16)
            height: 20
            verticalAlignment: Text.AlignVCenter
            elide: Text.ElideRight
            text: item.modelData.title
            font.pixelSize: 16
        }
        Label {
            x: root.isGrid ? 0 : 88
            y: root.isGrid ? cover.height + 30 : 35
            width: parent.width - x - (root.isGrid ? 0 : 16)
            height: 18
            verticalAlignment: Text.AlignVCenter
            elide: Text.ElideRight
            text: item.modelData.line
            color: "#99f4f6f7"
            font.pixelSize: 14
        }
        HoverHandler { id: hover }
        MouseArea {
            cursorShape: Qt.PointingHandCursor
            anchors.fill: parent
            anchors.bottomMargin: root.isGrid ? 26 : 0
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            onClicked: mouse => mouse.button === Qt.LeftButton ? root.open(item.modelData) : Pop.pageAt(item, Qt.point(mouse.x, mouse.y), item.modelData.kind, item.modelData.id)
        }
    }
}
