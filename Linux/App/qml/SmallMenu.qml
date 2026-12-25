import QtQuick
import VelaWindow
import QtQuick.Effects

/// The menu of songs and pages, with a second one next to it for the playlists. A press next to them closes both.
Item {
    id: root
    readonly property bool isOpen: visible
    property var items: []
    property point at
    /// 0: as wide as its words.
    property real wide: 0
    /// `at` is its right end.
    property bool endsThere: false
    /// The second menu's items, and the place in the first one they belong to.
    property var more: []
    property int opened: -1
    visible: false

    function close() { visible = false }
    Connections {
        target: Pop
        function onAskedSmall(items, x, y, width, endsThere) {
            root.opened = -1
            root.more = []
            root.items = items
            root.at = Qt.point(x, y)
            root.wide = width
            root.endsThere = endsThere
            root.visible = true
        }
    }
    MouseArea { anchors.fill: parent; cursorShape: Qt.ArrowCursor; acceptedButtons: Qt.AllButtons; hoverEnabled: true; onReleased: root.close(); onWheel: root.close() }

    component Box: Rectangle {
        id: box
        property var items: []
        property real wide: 0
        property int lit: -1
        /// Long names of playlists end in dots.
        property real most: 1000
        signal pressed(int index)
        width: wide || Math.min(most, rows.widest) + 8
        height: Math.min(root.height - 16, rows.height + 8)
        radius: 8
        color: "#1f1f1f"
        RectangularShadow { z: -1; anchors.fill: parent; radius: 8; blur: 24; offset: Qt.vector2d(0, 6); color: "#88000000" }
        MouseArea { anchors.fill: parent; cursorShape: Qt.ArrowCursor; onWheel: wheel => wheel.accepted = true }
        Flickable {
            id: view
            anchors.fill: parent
            anchors.margins: 4
            contentHeight: rows.height
            interactive: contentHeight > height
            clip: interactive
            boundsBehavior: Flickable.StopAtBounds
            Column {
                id: rows
                readonly property real widest: Math.max(...children.map(c => c.needed ?? 0))
                width: view.width
                Repeater {
                    model: box.items
                    Rectangle {
                        id: row
                        required property var modelData
                        required property int index
                        /// { icon, text, run }; an icon that is "" keeps its place empty. `more`: opens the second menu.
                        readonly property bool hasIcon: modelData.icon !== undefined
                        readonly property real needed: name.x + name.implicitWidth + 9
                        readonly property bool isStar: hasIcon && modelData.icon.startsWith("star")
                        width: rows.width
                        height: 31
                        radius: 6
                        color: hover.hovered || index === box.lit ? "#2e2e2e" : "transparent"
                        Accessible.role: Accessible.MenuItem
                        Accessible.name: modelData.text
                        Accessible.onPressAction: box.pressed(index)
                        PageIcon { visible: !row.isStar; x: 9 + (14 - width) / 2; name: row.isStar ? "" : row.modelData.icon ?? ""; size: row.modelData.size ?? 14; colour: "#c4c4c4"; anchors.verticalCenter: parent.verticalCenter }
                        Icon { visible: row.isStar; x: 9 + (14 - width) / 2; name: row.isStar ? row.modelData.icon : ""; size: 14.5; ratio: 1.05; colour: "#c4c4c4"; anchors.verticalCenter: parent.verticalCenter }
                        PageText { id: name; x: row.hasIcon ? 32 : 9; width: parent.width - x - 9; height: 31; elide: Text.ElideRight; text: row.modelData.text; size: 13; color: "#f2f2f2" }
                        HoverHandler { id: hover }
                        MouseArea { cursorShape: Qt.PointingHandCursor; anchors.fill: parent; onClicked: box.pressed(row.index) }
                    }
                }
            }
        }
    }
    Box {
        id: first
        x: Math.max(8, Math.min(root.at.x - (root.endsThere ? width : 0), root.width - width))
        y: Math.max(8, Math.min(root.at.y, root.height - 8 - height))
        items: root.items
        wide: root.wide
        lit: root.opened
        onPressed: index => {
            const item = root.items[index]
            if (item.more) {
                root.more = item.more()
                root.opened = index
                return
            }
            root.close()
            item.run()
        }
    }
    Box {
        visible: root.opened >= 0
        most: 280
        items: root.more
        x: first.x - 4 - width >= 8 ? first.x - 4 - width : first.x + first.width + 4
        y: Math.max(8, Math.min(first.y + root.opened * 31, root.height - 8 - height))
        onPressed: index => {
            const item = root.more[index]
            root.close()
            item.run()
        }
    }
}
