import QtQuick
import VelaWindow

/// The black over the whole window, what the window's own top does, and Back: for the pages before Vela itself.
Item {
    id: root
    property real corner: 12
    property bool canGoBack: false
    signal wentBack
    anchors.fill: parent

    Rectangle { anchors.fill: parent; radius: root.corner; color: "black" }
    MouseArea { anchors.fill: parent; cursorShape: Qt.ArrowCursor; hoverEnabled: true; acceptedButtons: Qt.AllButtons; onWheel: wheel => wheel.accepted = true }
    Item {
        width: parent.width
        height: 38
        DragHandler { target: null; onActiveChanged: if (active) root.Window.window.startSystemMove() }
        TapHandler { onDoubleTapped: root.Window.window.grow() }
    }
    IconButton { x: parent.width - 74; y: 5; width: 28; height: 28; colour: "#f4f6f7"; hoverBack: "#1affffff"; icon: "line"; size: 12; label: "Minimise"; onClicked: root.Window.window.showMinimized() }
    IconButton { x: parent.width - 38; y: 5; width: 28; height: 28; colour: "#f4f6f7"; hoverBack: "#1affffff"; icon: "cross"; size: 11; label: "Close"; onClicked: root.Window.window.close() }

    Rectangle {
        x: 16
        y: 16
        width: 44
        height: 44
        radius: 22
        visible: root.canGoBack
        color: backHover.hovered ? "#2effffff" : "#1affffff"
        border.width: 1
        border.color: "#2effffff"
        Accessible.role: Accessible.Button
        Accessible.name: "Back"
        Accessible.onPressAction: root.wentBack()
        Icon { name: "back"; size: 10.5; ratio: 0.563; x: 15; anchors.verticalCenter: parent.verticalCenter }
        HoverHandler { id: backHover }
        MouseArea { cursorShape: Qt.PointingHandCursor; anchors.fill: parent; onClicked: root.wentBack() }
    }
}
