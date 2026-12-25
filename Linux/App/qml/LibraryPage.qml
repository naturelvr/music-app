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
        return [{ kind: "liked", id: "", title: "Liked Songs", line: "Playlist" }, ...items]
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
            x: root.width - 18 - 40 - root.leftMargin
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
    }
    footer: Item { width: 1; height: root.isGrid ? 4 : 30 }

    delegate: Item {
        id: item
        required property var modelData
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
            anchors.fill: parent
            anchors.bottomMargin: root.isGrid ? 26 : 0
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            onClicked: mouse => mouse.button === Qt.LeftButton ? root.open(item.modelData) : Pop.pageAt(item, Qt.point(mouse.x, mouse.y), item.modelData.kind, item.modelData.id)
        }
    }
}
