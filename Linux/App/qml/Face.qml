import QtQuick
import VelaWindow

/// The person's photo, or the first letter of their name.
Rectangle {
    id: root
    property real letterSize: 15
    color: "#2a2b2e"
    Label {
        anchors.centerIn: parent
        visible: !photo.isReady && Mine.letter !== ""
        text: Mine.letter
        font.family: look.title
        font.weight: Font.DemiBold
        font.pixelSize: root.letterSize
    }
    Icon { name: "person"; size: root.letterSize * 1.07; ratio: 0.936; anchors.centerIn: parent; visible: !photo.isReady && Mine.letter === ""; colour: "#f4f6f7" }
    Picture { id: photo; anchors.fill: parent; corners: Qt.vector4d(root.radius, root.radius, root.radius, root.radius); addresses: Mine.photo }
}
