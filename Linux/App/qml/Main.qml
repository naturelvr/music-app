import QtQuick
import VelaWindow

Window {
    id: window
    width: 1200
    height: 780
    minimumWidth: 1120
    minimumHeight: 700
    visible: true
    title: "Vela"
    color: "transparent"
    flags: Qt.Window | Qt.FramelessWindowHint

    readonly property bool isFull: visibility === Window.Maximized || visibility === Window.FullScreen
    readonly property real corner: isFull ? 0 : 12
    readonly property bool isWide: width > 1400

    // MARK: The pages, as steps to go back and forward on

    property var steps: ["search"]
    property int step: 0
    readonly property string page: steps[step]
    function show(page) {
        big.close()
        if (page === window.page) return
        steps = [...steps.slice(0, step + 1), page]
        step += 1
    }
    function grow() { isFull ? showNormal() : showMaximized() }

    property bool isQueueOpen: false

    Item {
        id: stage
        anchors.fill: parent

        Item {
            id: frame
            anchors.fill: parent
            visible: !big.isCovering
            Rectangle { anchors.fill: parent; radius: window.corner; color: "black" }

            // No title bar: the strip at the top moves the window.
            Item {
                width: parent.width
                height: 38
                DragHandler { target: null; onActiveChanged: if (active) window.startSystemMove() }
                TapHandler { onDoubleTapped: window.grow() }
            }

            Item {
                id: panel
                x: 68
                y: 38
                width: parent.width - 68 - space
                height: parent.height - 38 - 76
                readonly property real queueWidth: window.isWide ? 452 : 360
                property real space: window.isQueueOpen ? queueWidth : 6
                Behavior on space { enabled: frame.visible; NumberAnimation { duration: 220; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.3, 0.9, 0.3, 1, 1, 1] } }
                clip: true
                Rectangle { anchors.fill: parent; color: "#121416" }
                SearchPage { id: search; anchors.fill: parent; visible: window.page === "search" }
                LaterPage { anchors.fill: parent; page: window.page; visible: window.page !== "search" }
                // The frame's black over the corners.
                Rectangle { anchors.fill: parent; anchors.margins: -20; radius: 34; color: "transparent"; border.width: 20; border.color: "black" }
            }
            QueueList {
                readonly property real part: (panel.space - 6) / (panel.queueWidth - 6)
                x: parent.width - width * part
                y: 38
                width: panel.queueWidth
                height: panel.height
                opacity: part
                visible: part > 0
            }

            component Arrow: IconButton { y: 5; width: 28; height: 28; size: 8.7; ratio: 0.563; colour: "#f4f6f7"; hoverBack: "#1affffff" }
            Arrow { x: 75; icon: "back"; label: "Back"; enabled: window.step > 0; opacity: enabled ? 1 : 0.28; onClicked: window.step -= 1 }
            Arrow { x: 103; icon: "forward"; label: "Forward"; enabled: window.step < window.steps.length - 1; opacity: enabled ? 1 : 0.28; onClicked: window.step += 1 }
            component Frame: IconButton { y: 5; width: 28; height: 28; colour: "#f4f6f7"; hoverBack: "#1affffff" }
            Frame { x: parent.width - 74; icon: "line"; size: 12; label: "Minimise"; onClicked: window.showMinimized() }
            Frame { x: parent.width - 38; icon: "cross"; size: 11; label: "Close"; onClicked: window.close() }

            Bar {
                x: 68
                y: parent.height - 72
                width: parent.width - 74
                isQueueOpen: window.isQueueOpen
                onOpened: big.open()
                onQueuePressed: window.isQueueOpen = !window.isQueueOpen
            }
            Side { height: parent.height; page: window.page; onChosen: page => window.show(page) }
        }

        BigPlayer { id: big; width: parent.width; height: parent.height; corner: window.corner }
    }
    PopMenu { id: menu; anchors.fill: parent; behind: stage }

    // Lies over everything and only watches: a press next to the search field ends typing.
    Item {
        anchors.fill: parent
        PointHandler { onActiveChanged: if (active) search.pressed(point.scenePosition) }
    }

    // The edges make the window bigger and smaller.
    Repeater {
        model: window.isFull ? [] : [Qt.LeftEdge, Qt.RightEdge, Qt.TopEdge, Qt.BottomEdge, Qt.TopEdge | Qt.LeftEdge, Qt.TopEdge | Qt.RightEdge,
                                     Qt.BottomEdge | Qt.LeftEdge, Qt.BottomEdge | Qt.RightEdge]
        MouseArea {
            required property int modelData
            readonly property bool isLeft: modelData & Qt.LeftEdge
            readonly property bool isRight: modelData & Qt.RightEdge
            readonly property bool isTop: modelData & Qt.TopEdge
            readonly property bool isBottom: modelData & Qt.BottomEdge
            readonly property bool isCorner: (isLeft || isRight) && (isTop || isBottom)
            x: isRight ? window.width - width : isLeft ? 0 : 10
            y: isBottom ? window.height - height : isTop ? 0 : 10
            width: isCorner ? 10 : isLeft || isRight ? 4 : window.width - 20
            height: isCorner ? 10 : isTop || isBottom ? 4 : window.height - 20
            cursorShape: isCorner ? (isLeft === isTop ? Qt.SizeFDiagCursor : Qt.SizeBDiagCursor) : isLeft || isRight ? Qt.SizeHorCursor : Qt.SizeVerCursor
            onPressed: window.startSystemResize(modelData)
        }
    }

    Shortcut { sequence: "Space"; enabled: !search.isTyping || big.isOpen; onActivated: Now.toggle() }
    // One press, one jump: held down it would run through the song in a second.
    Shortcut { sequence: "Left"; autoRepeat: false; enabled: !search.isTyping || big.isOpen; onActivated: Now.jump(-5) }
    Shortcut { sequence: "Right"; autoRepeat: false; enabled: !search.isTyping || big.isOpen; onActivated: Now.jump(5) }
    Shortcut { sequence: "Escape"; enabled: menu.isOpen || big.isOpen; onActivated: menu.isOpen ? menu.close() : big.close() }
    Component.onCompleted: search.start()
}
