import QtQuick
import VelaWindow

/// Why a page isn't there, and grey rows while it comes.
Item {
    id: root
    property bool isLoading: false
    property string problem: ""
    /// Rows with a number instead of a cover.
    property bool isLow: false
    readonly property real step: isLow ? 44 : 64
    signal again
    width: 600 // a column skips what has none
    height: isLoading ? 8 * step : 64
    visible: isLoading || problem !== ""

    Item {
        visible: root.isLoading
        SequentialAnimation on opacity {
            running: root.isLoading && root.visible
            loops: Animation.Infinite
            NumberAnimation { from: 0.55; to: 1; duration: 800; easing.type: Easing.InOutQuad }
            NumberAnimation { from: 1; to: 0.55; duration: 800; easing.type: Easing.InOutQuad }
        }
        Repeater {
            model: [150, 190, 120, 170, 140, 200, 130, 160]
            Item {
                required property int index
                required property real modelData
                y: index * root.step
                Rectangle { x: 8; y: 8; width: 48; height: 48; radius: 6; color: "#14ffffff"; visible: !root.isLow }
                Rectangle { x: 72; y: root.isLow ? 16 : 15; width: parent.modelData; height: 12; radius: 6; color: "#14ffffff" }
                Rectangle { x: 72; y: 38; width: parent.modelData * 0.63; height: 10; radius: 5; color: "#14ffffff"; visible: !root.isLow }
            }
        }
    }
    Row {
        x: 8
        height: 64
        spacing: 8
        visible: root.problem !== ""
        PageText { height: 64; text: root.problem; color: "#a3a3a3"; size: 15 }
        PageText {
            height: 64
            text: "Try again"
            color: Chosen.accent
            size: 15
            Accessible.role: Accessible.Button
            Accessible.name: text
            MouseArea { cursorShape: Qt.PointingHandCursor; anchors.fill: parent; onClicked: root.again() }
        }
    }
}
