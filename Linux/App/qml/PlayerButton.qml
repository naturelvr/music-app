import QtQuick

/// A button of the player: 80 x 70 to press, a soft circle that flashes behind it.
Item {
    id: root
    default property alias content: holder.data
    required property string label
    property bool dips: false
    signal clicked

    width: 80
    height: 70
    Accessible.role: Accessible.Button
    Accessible.name: label
    Accessible.onPressAction: press()

    function press() {
        flash.restart()
        if (dips) dip.restart()
        clicked()
    }

    Rectangle {
        id: circle
        anchors.centerIn: parent
        width: 68
        height: 68
        radius: 34
        opacity: 0
    }
    Item { id: holder; anchors.fill: parent }

    SequentialAnimation {
        id: flash
        NumberAnimation { target: circle; property: "opacity"; from: 0; to: 0.15; duration: 80 }
        NumberAnimation { target: circle; property: "opacity"; to: 0; duration: 320 }
    }
    SequentialAnimation {
        id: dip
        NumberAnimation { target: holder; property: "scale"; from: 1; to: 0.8; duration: 88; easing.type: Easing.InOutQuad }
        NumberAnimation { target: holder; property: "scale"; to: 1.05; duration: 160; easing.type: Easing.InOutQuad }
        NumberAnimation { target: holder; property: "scale"; to: 0.99; duration: 137; easing.type: Easing.InOutQuad }
        NumberAnimation { target: holder; property: "scale"; to: 1; duration: 165; easing.type: Easing.InOutQuad }
    }
    TapHandler { gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: root.press() }
}
