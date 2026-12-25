import QtQuick

Item {
    id: root
    required property var modelData
    property bool isCurrent: false
    signal clicked

    width: ListView.view.width
    height: 64
    Accessible.role: Accessible.Button
    Accessible.name: modelData.title + ", " + modelData.artist
    Accessible.onPressAction: clicked()

    Rectangle {
        x: 8
        y: -8
        width: parent.width - 16
        height: 64
        radius: 8
        opacity: tap.pressed ? 0.11 : hover.hovered ? 0.07 : 0
        Behavior on opacity { NumberAnimation { duration: 150 } }
    }
    Picture {
        x: 16
        width: 48
        height: 48
        corners: Qt.vector4d(4, 4, 4, 4)
        addresses: root.modelData.covers
    }
    Label {
        x: 76
        y: 4.7
        width: parent.width - 76 - 96
        height: 21
        verticalAlignment: Text.AlignVCenter
        elide: Text.ElideRight
        text: root.modelData.title
        color: root.isCurrent ? "#0091ff" : "#f4f6f7"
        font.pixelSize: 16
    }
    Label {
        x: 76
        y: 26.3
        width: parent.width - 76 - 96
        height: 18
        verticalAlignment: Text.AlignVCenter
        elide: Text.ElideRight
        text: root.modelData.artist
        color: "#b3f4f6f7"
        font.pixelSize: 14
    }
    Label {
        anchors.right: parent.right
        anchors.rightMargin: 24
        y: 15
        height: 18
        verticalAlignment: Text.AlignVCenter
        text: root.modelData.length
        color: "#99f4f6f7"
        font.pixelSize: 14
        font.features: { "tnum": 1 }
    }
    // The place to press lies where the light under the mouse is: 8 higher than the row.
    Item {
        y: -8
        width: parent.width
        height: 64
        HoverHandler { id: hover }
        TapHandler { id: tap; gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: root.clicked() }
    }
}
