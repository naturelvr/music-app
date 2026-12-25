import QtQuick
import VelaWindow
import QtQuick.Effects

/// A menu over everything. A press next to it closes it.
Item {
    id: root
    /// What lies behind; it shows through, blurred.
    required property Item behind
    readonly property bool isOpen: visible
    property var items: []
    property point at
    property bool isAbove: false
    visible: false

    function close() { visible = false }
    Connections {
        target: Pop
        function onAsked(items, x, y, isAbove, width) {
            root.items = items
            root.at = Qt.point(x, y)
            root.isAbove = isAbove
            box.width = width
            root.visible = true
        }
    }
    MouseArea {
        cursorShape: Qt.ArrowCursor
        anchors.fill: parent
        acceptedButtons: Qt.AllButtons
        hoverEnabled: true
        // Only when it is let go: what lies below would take the rest of the press.
        onReleased: root.close()
        onWheel: root.close()
    }

    RectangularShadow { anchors.fill: box; radius: 14; blur: 40; offset: Qt.vector2d(0, 12); color: "#80000000" }
    Rectangle { id: shape; width: box.width; height: box.height; radius: 14; color: "#2a2b2e"; visible: false; layer.enabled: true }
    ShaderEffectSource {
        id: copy
        sourceItem: root.visible ? root.behind : null
        sourceRect: Qt.rect(box.x, box.y, box.width, box.height)
        width: box.width
        height: box.height
        visible: false
    }
    MultiEffect {
        source: copy
        anchors.fill: box
        autoPaddingEnabled: false
        blurEnabled: true
        blur: 1
        blurMax: 48
        saturation: 0.6
        maskEnabled: true
        maskSource: shape
        maskThresholdMin: 0.5
        maskSpreadAtMin: 1
    }
    Rectangle {
        id: box
        x: Math.max(8, Math.min(root.at.x, root.width - 8 - width))
        y: Math.max(8, Math.min(root.isAbove ? root.at.y - height : root.at.y, root.height - 8 - height))
        width: 250
        height: rows.height + 14
        radius: 14
        color: "#cc2a2b2e"
        border.width: 1
        border.color: "#24ffffff"
        MouseArea { anchors.fill: parent; cursorShape: Qt.ArrowCursor }

        Column {
            id: rows
            x: 7
            y: 7
            width: parent.width - 14
            Repeater {
                model: root.items
                Rectangle {
                    id: row
                    /// null: a line between two groups.
                    required property var modelData
                    readonly property bool isLine: modelData === null
                    width: rows.width
                    height: isLine ? 13 : 36
                    radius: 9
                    enabled: !isLine
                    Rectangle { visible: row.isLine; x: 10; y: 6; width: parent.width - 20; height: 1; color: "#24ffffff" }
                    color: hover.hovered && !isLine ? "#1fffffff" : "transparent"
                    Accessible.role: Accessible.MenuItem
                    Accessible.name: modelData?.text ?? ""
                    Accessible.onPressAction: press()
                    function press() {
                        root.close()
                        modelData.run()
                    }
                    Icon {
                        name: row.modelData?.icon ?? ""
                        visible: name !== ""
                        ratio: row.modelData?.ratio ?? 1
                        size: ratio > 1 ? 17 : 17 * ratio
                        x: 10 + (19 - width) / 2
                        anchors.verticalCenter: parent.verticalCenter
                    }
                    Label {
                        x: row.modelData?.icon ? 41 : 10
                        width: parent.width - x - 33
                        height: parent.height
                        verticalAlignment: Text.AlignVCenter
                        elide: Text.ElideRight
                        text: row.modelData?.text ?? ""
                        font.pixelSize: 15
                    }
                    Icon {
                        name: "check"
                        ratio: 1.008
                        size: 13
                        colour: Chosen.accent
                        visible: row.modelData?.isChecked ?? false
                        anchors.right: parent.right
                        anchors.rightMargin: 10
                        anchors.verticalCenter: parent.verticalCenter
                    }
                    HoverHandler { id: hover; cursorShape: Qt.PointingHandCursor }
                    TapHandler { onTapped: row.press() }
                }
            }
        }
    }
}
