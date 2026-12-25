import QtQuick
import VelaWindow

/// The cover of something in the library: a picture, four of them, a round photo, the star of Liked Songs, or a note while it is empty.
Item {
    id: root
    /// { kind, covers, grid }
    property var what: ({})
    property real corner: 6
    readonly property var grid: what.grid ?? []
    readonly property bool isStar: what.kind === "liked"

    Rectangle {
        anchors.fill: parent
        visible: !root.isStar && !root.grid.length && !(root.what.covers ?? []).length
        radius: root.what.kind === "artist" ? width / 2 : root.corner
        color: "#14ffffff"
        Icon { name: root.what.kind === "artist" ? "person" : "note"; ratio: root.what.kind === "artist" ? 0.936 : 0.605; size: parent.width * 0.21; colour: "#99f4f6f7"; anchors.centerIn: parent }
    }
    Picture {
        anchors.fill: parent
        visible: isReady && !root.grid.length && !root.isStar
        readonly property real c: root.what.kind === "artist" ? width / 2 : root.corner
        corners: Qt.vector4d(c, c, c, c)
        addresses: root.what.covers ?? []
    }
    Repeater {
        model: root.grid
        Picture {
            required property int index
            required property var modelData
            readonly property int half: Math.round(root.width / 2)
            x: index % 2 * half
            y: Math.floor(index / 2) * half
            width: index % 2 ? root.width - half : half
            height: index > 1 ? root.height - half : half
            // Top left, top right, bottom right, bottom left.
            corners: Qt.vector4d(index === 0 ? root.corner : 0, index === 1 ? root.corner : 0, index === 3 ? root.corner : 0, index === 2 ? root.corner : 0)
            addresses: modelData
        }
    }
    ShaderEffect {
        visible: root.isStar
        anchors.fill: parent
        property real corner: root.corner
        property vector2d size: Qt.vector2d(width, height)
        fragmentShader: "../shaders/liked.frag.qsb"
        Icon { name: "starfill"; ratio: 1.05; size: parent.width * (root.width < 100 ? 0.5 : 0.46); anchors.centerIn: parent; colour: "white" }
    }
}
