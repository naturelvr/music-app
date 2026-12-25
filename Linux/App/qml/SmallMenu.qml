import QtQuick
import VelaWindow
import QtQuick.Effects

/// The menu of songs and pages. A press next to it closes it.
Item {
    id: root
    readonly property bool isOpen: visible
    property var items: []
    property point at
    /// 0: as wide as its words.
    property real wide: 0
    visible: false

    function close() { visible = false }
    Connections {
        target: Pop
        function onAskedSmall(items, x, y, width) {
            root.items = items
            root.at = Qt.point(x, y)
            root.wide = width
            root.visible = true
        }
    }
    MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; hoverEnabled: true; onReleased: root.close(); onWheel: root.close() }

    RectangularShadow { anchors.fill: box; radius: 8; blur: 24; offset: Qt.vector2d(0, 6); color: "#88000000" }
    Rectangle {
        id: box
        x: Math.max(8, Math.min(root.at.x, root.width - width))
        y: Math.max(8, Math.min(root.at.y, root.height - 8 - height))
        width: root.wide || rows.widest + 8
        height: rows.height + 8
        radius: 8
        color: "#1f1f1f"
        MouseArea { anchors.fill: parent }
        Column {
            id: rows
            readonly property real widest: Math.max(...children.map(c => c.needed ?? 0))
            x: 4
            y: 4
            width: parent.width - 8
            Repeater {
                model: root.items
                Rectangle {
                    id: row
                    required property var modelData
                    /// { icon, text, run }; an icon that is "" keeps its place empty.
                    readonly property bool hasIcon: modelData.icon !== undefined
                    readonly property real needed: name.x + name.implicitWidth + 9
                    width: rows.width
                    height: 31
                    radius: 6
                    color: hover.hovered ? "#2e2e2e" : "transparent"
                    Accessible.role: Accessible.MenuItem
                    Accessible.name: modelData.text
                    Accessible.onPressAction: press()
                    function press() {
                        const run = modelData.run
                        root.close()
                        run()
                    }
                    PageIcon { x: 9; name: row.modelData.icon ?? ""; size: 14; colour: "#c4c4c4"; anchors.verticalCenter: parent.verticalCenter }
                    PageText { id: name; x: row.hasIcon ? 32 : 9; width: parent.width - x - 9; height: 31; elide: Text.ElideRight; text: row.modelData.text; size: 13; color: "#f2f2f2" }
                    HoverHandler { id: hover }
                    MouseArea { anchors.fill: parent; onClicked: row.press() }
                }
            }
        }
    }
}
