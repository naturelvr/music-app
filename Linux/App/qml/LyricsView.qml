import QtQuick
import VelaWindow

/// The lyrics of the big player. The line that is sung stays at 38 % of the height; the wheel moves them freely
/// for a while, a click on a line goes there.
Item {
    id: root
    property real size: 30
    readonly property var lyrics: Now.lyrics
    readonly property bool isThere: lyrics.status === "loaded"
    readonly property bool isStill: isThere && lyrics.still
    property real time: 0
    /// Where the line that is sung is held.
    readonly property real middle: 6 + (height - 12) * 0.38
    /// The row that is held: the first one still being sung, else the last one that began (`LyricsTiming.anchor`).
    property int held: -1
    property bool isManual: false
    /// Where the first row is.
    property real first: middle + 80
    readonly property real lowest: Math.min(middle - column.height + 60, middle)

    onLyricsChanged: {
        isManual = false
        held = -1
        look_()
        settle(false)
        appear.restart()
    }
    onVisibleChanged: if (visible) { look_(); settle(false) }
    onHeightChanged: settle(false)
    onHeldChanged: if (!isManual) settle(true)

    function look_() {
        if (lyrics.status !== "loaded" || lyrics.still) return
        time = Now.place()
        const rows = lyrics.rows
        let last = -1
        for (let i = 0; i < rows.length && time >= rows[i].start; i++) {
            last = i
            if (time < rows[i].end) break
        }
        held = last
    }
    function goal() {
        if (isStill) return Math.min(110, middle)
        const row = rows.itemAt(Math.max(0, held))
        return middle - (row ? row.y : 0) + (held < 0 ? 80 : 0)
    }
    function settle(moves) {
        way.stop()
        const to = goal()
        if (!moves || !visible) { first = to; return }
        way.to = to
        way.duration = 700
        way.easing.bezierCurve = [0.3, 0.9, 0.3, 1, 1, 1]
        way.start()
    }
    /// Back after the wheel (`LyricsReturn`).
    function comeBack() {
        isManual = false
        const to = goal()
        way.to = to
        way.duration = Math.min(1.15, 0.55 + Math.abs(to - first) / 2600) * 1000
        way.easing.bezierCurve = [0.45, 0, 0.15, 1, 1, 1]
        way.start()
    }
    NumberAnimation { id: way; target: root; property: "first"; easing.type: Easing.BezierSpline }
    NumberAnimation { id: appear; target: root; property: "opacity"; from: 0; to: 1; duration: 260; easing.type: Easing.OutQuad }

    FrameAnimation { running: root.visible && root.isThere && !root.isStill && Now.runs; onTriggered: root.look_() }
    Connections {
        target: Now
        function onToldAtChanged() { if (root.visible) root.look_() }
    }
    Timer { id: rest; interval: 3000; onTriggered: root.comeBack() }

    Item {
        id: page
        anchors.fill: parent
        clip: true
        Column {
            id: column
            x: 12
            y: root.first
            width: parent.width - 12 - 56
            spacing: root.size * 0.95
            // Its place follows the rows, also when a new width breaks them differently.
            onHeightChanged: if (!root.isManual && !way.running) root.settle(false)
            Repeater {
                id: rows
                model: root.isThere ? root.lyrics.rows : []
                LyricsRow {
                    id: line
                    required property int index
                    required property var modelData
                    row: modelData
                    isStill: root.isStill
                    size: root.size
                    time: root.time
                    isHeld: index === root.held
                    width: column.width
                    TapHandler { enabled: !root.isStill && !line.isGap; gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: { Now.seek(line.row.start); if (root.isManual) root.comeBack() } }
                }
            }
            Label { visible: root.isThere; text: "Lyrics from " + (root.lyrics.credit ?? ""); color: "#80ffffff"; font.pixelSize: 14 }
        }
        layer.enabled: true
        layer.effect: ShaderEffect {
            property vector2d size: Qt.vector2d(width, height)
            fragmentShader: "../shaders/lyrics.frag.qsb"
        }
    }
    WheelHandler {
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
        onWheel: event => {
            if (!root.isThere) return
            way.stop()
            root.isManual = !root.isStill
            const step = event.pixelDelta.y || event.angleDelta.y / 120 * 80
            root.first = Math.max(root.lowest, Math.min(root.goalTop, root.first + step))
            if (root.isManual) rest.restart()
        }
    }
    readonly property real goalTop: isStill ? Math.min(110, middle) : middle + 80

    Label {
        x: 12
        y: root.height * 0.38
        visible: !root.isThere && Now.hasSong && root.lyrics.status !== "loading"
        text: root.lyrics.status === "failed" ? "The lyrics didn’t load." : "No lyrics for this song"
        color: "#99ffffff"
        font.pixelSize: 17
    }
}
