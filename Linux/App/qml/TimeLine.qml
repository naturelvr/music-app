import QtQuick
import VelaWindow

/// A line to jump on: thicker under the pointer; a click jumps there, and a drag follows the pointer, also off the line.
Item {
    id: root
    /// 0...1
    property real value: 0
    property real thin: 4
    property real thick: 6
    property color fill: Now.highlight
    property color track: "#2effffff"
    property color trackHover: "#59ffffff"
    property bool isLoading: false
    readonly property bool isHeld: area.pressed
    readonly property real shown: isHeld ? area.held : value
    readonly property bool isWide: area.pressed || area.containsMouse
    /// While dragging, and at the end of it.
    signal moved(real value)
    signal dropped(real value)

    height: 18

    Rectangle {
        id: line
        anchors.verticalCenter: parent.verticalCenter
        width: parent.width
        height: root.isWide ? root.thick : root.thin
        radius: height / 2
        color: root.isWide ? root.trackHover : root.track
        Behavior on height { NumberAnimation { duration: 120; easing.type: Easing.OutQuad } }
        Behavior on color { ColorAnimation { duration: 200; easing.type: Easing.OutQuad } }

        Rectangle {
            width: parent.width * Math.min(1, Math.max(0, root.shown))
            height: parent.height
            radius: Math.min(line.radius, width / 2)
            color: root.fill
        }
        Item {
            anchors.fill: parent
            clip: true
            visible: root.isLoading
            Rectangle {
                width: 120
                height: parent.height
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0; color: "#00ffffff" }
                    GradientStop { position: 0.5; color: "#bfffffff" }
                    GradientStop { position: 1; color: "#00ffffff" }
                }
                NumberAnimation on x { running: root.isLoading && root.visible; from: -120; to: root.width; duration: 1300; loops: Animation.Infinite; easing.type: Easing.InOutQuad }
            }
        }
    }
    MouseArea {
        cursorShape: Qt.PointingHandCursor
        id: area
        property real held: 0
        anchors.fill: parent
        hoverEnabled: true
        preventStealing: true
        function follow(x) {
            held = Math.min(1, Math.max(0, x / width))
            root.moved(held)
        }
        onPressed: mouse => follow(mouse.x)
        onPositionChanged: mouse => { if (pressed) follow(mouse.x) }
        onReleased: root.dropped(held)
    }
}
