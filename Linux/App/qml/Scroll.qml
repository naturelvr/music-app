import QtQuick

/// How a page scrolls. A notch of the mouse's wheel moves it 120 points, soft at the end. On Linux nothing says how a
/// swipe on the touchpad goes on after the fingers lift: it glides on from here. Lies in the list or page it moves.
WheelHandler {
    id: root
    required property Flickable view
    property bool isSideways: false
    /// Where the wheel sends the page, NaN without it.
    property real aim: NaN
    property var steps: []
    /// The wheel moves the view.
    signal taken

    readonly property real low: isSideways ? view.originX : view.originY
    readonly property real high: Math.max(low, low + (isSideways ? view.contentWidth - view.width : view.contentHeight - view.height))
    function place() { return isSideways ? view.contentX : view.contentY }
    function put(to) {
        if (isSideways) view.contentX = to
        else view.contentY = to
    }
    function stop() {
        aim = NaN
        view.cancelFlick()
    }

    orientation: isSideways ? Qt.Horizontal : Qt.Vertical
    acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
    onWheel: event => {
        event.accepted = event.phase === Qt.NoScrollPhase
        if (event.accepted) {
            taken()
            view.cancelFlick()
            const notches = (isSideways ? event.angleDelta.x : event.angleDelta.y) / 120
            aim = Math.min(high, Math.max(low, (isNaN(aim) ? place() : aim) - notches * 120))
        } else if (event.phase === Qt.ScrollBegin) {
            stop()
            steps = []
        } else if (event.phase === Qt.ScrollUpdate) {
            aim = NaN
            steps = [...steps.slice(-20), { at: Date.now(), x: event.pixelDelta.x, y: event.pixelDelta.y }]
        } else if (event.phase === Qt.ScrollEnd) {
            const last = steps.filter(s => Date.now() - s.at < 90)
            steps = []
            if (last.length < 3) return
            const time = Math.max(1, last[last.length - 1].at - last[0].at) / 1000
            const x = last.slice(1).reduce((sum, s) => sum + s.x, 0) / time, y = last.slice(1).reduce((sum, s) => sum + s.y, 0) / time
            // A row in a page goes on only when the swipe was along it, the page only when it wasn't.
            if (isSideways !== Math.abs(x) > Math.abs(y)) return
            if (Math.abs(isSideways ? x : y) > 150) Qt.callLater(() => view.flick(isSideways ? x : 0, isSideways ? 0 : y))
        }
    }
    property FrameAnimation run: FrameAnimation {
        running: !isNaN(root.aim) && root.view.visible
        onTriggered: {
            const to = Math.min(root.high, Math.max(root.low, root.aim)), rest = to - root.place()
            const isDone = Math.abs(rest) < 0.5
            root.put(isDone ? to : root.place() + rest * (1 - Math.exp(-Math.min(frameTime, 1 / 30) / 0.06)))
            if (isDone) root.aim = NaN
        }
    }
}
