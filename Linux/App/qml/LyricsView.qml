import QtQuick
import VelaWindow

/// The lyrics of the big player. The line that is sung is held at 38 % of the height. The page moves on a little before
/// the next line is sung, so that line is in place in time, and every row further down follows a little later. They
/// scroll freely; a few seconds after the last scroll the page moves back in one piece (the iPhone's `LyricsReturn`).
/// A click on a line goes there.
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
    property bool isJump: false
    /// How long before its first word a line is brought into place, in seconds.
    readonly property real lead: 0.4
    /// The hand has the page.
    property bool isManual: false

    onLyricsChanged: {
        isManual = false
        rest.stop()
        tapped = -1
        held = -1
        look_()
        place()
        appear.restart()
    }
    onVisibleChanged: if (visible) { isManual = false; look_(); place() }
    onHeightChanged: place()
    onHeldChanged: follow()

    /// A row that was clicked stays held while the player goes there.
    property int tapped: -1
    property double tappedAt: 0

    function look_() {
        if (lyrics.status !== "loaded" || lyrics.still) return
        const now = Now.place()
        if (now > time + 1.5 || now < time - 0.3) jump()
        time = now
        const rows = lyrics.rows
        let last = -1
        for (let i = 0; i < rows.length && time + lead >= rows[i].start; i++) {
            last = i
            if (time + lead < rows[i].end) break
        }
        if (tapped >= 0 && last !== tapped && Date.now() - tappedAt < 1500) return
        tapped = -1
        held = last
    }
    /// The song goes on somewhere else: the page follows, also from under the hand.
    function jump() {
        isJump = true
        way = null
        aim = -1
        isManual = false
        rest.stop()
        page.cancelFlick()
        Qt.callLater(() => isJump = false)
    }
    function go(index) {
        tapped = index
        tappedAt = Date.now()
        jump()
        Now.seek(lyrics.rows[index].start)
        if (held === index) follow()
        else held = index
    }

    // MARK: Moving

    /// The page's place with the held row at `middle`.
    function goal() { return isStill || held < 0 ? 0 : 80 + (rows.itemAt(held)?.y ?? 0) }

    /// How far each row still hangs behind the page.
    property var lags: []
    /// A line change under way: { page, rows, to, held, passed, movesPage }.
    property var glide: null
    /// The way back after scrolling: { from, goal, length, passed }.
    property var way: null
    /// Where the wheel sends the page, -1 without it.
    property real aim: -1

    /// The hand takes the page.
    function take() {
        if (isStill) return
        isManual = true
        way = null
        // The rows still come together.
        if (glide) glide.movesPage = false
        rest.restart()
    }
    function wheel(notches) {
        take()
        page.cancelFlick()
        aim = Math.min(Math.max(0, page.contentHeight - page.height), Math.max(0, (aim < 0 ? page.contentY : aim) - notches * 120))
    }

    /// At once.
    function place() {
        if (isManual) return
        if (swap.running) {
            swap.stop()
            opacity = 1
        }
        settle()
    }
    function settle() {
        glide = null
        way = null
        aim = -1
        lags = []
        page.contentY = goal()
    }
    function follow() {
        if (isManual || way) return
        if (!visible) return place()
        // The old place is fading out.
        if (swap.running && opacity > 0 && !swap.isIn) return
        const to = goal()
        if (isJump && Math.abs(to - page.contentY) > height / 2) return swap.restart()
        if (Math.abs(to - page.contentY) <= 0.5 && !glide) return
        const at = page.contentY
        // Also while one is still under way: every row goes on from where it is.
        glide = { page: at, rows: Array.from({ length: rows.count + 1 }, (_, i) => at - (lags[i] ?? 0)), to: to, held: Math.max(0, held), passed: 0, movesPage: true,
                  // A jump of a few lines goes in one piece.
                  delay: isJump ? 0 : 0.028 }
    }
    function comeBack() {
        if (!isManual) return
        isManual = false
        aim = -1
        page.cancelFlick()
        const to = goal()
        way = { from: page.contentY, goal: to, length: Math.min(1.15, 0.55 + Math.abs(to - page.contentY) / 2600), passed: 0 }
    }
    /// CSS's cubic-bezier (`LyricsCurve`).
    function curve(x, x1, y1, x2, y2) {
        if (x <= 0) return 0
        if (x >= 1) return 1
        const at = (t, a, b) => 3 * (1 - t) * (1 - t) * t * a + 3 * (1 - t) * t * t * b + t * t * t
        let low = 0, high = 1, t = x
        for (let i = 0; i < 24; i++) {
            if (at(t, x1, x2) < x) low = t
            else high = t
            t = (low + high) / 2
        }
        return at(t, y1, y2)
    }
    function move(seconds) {
        if (glide) {
            const g = glide
            // A frame that comes late slows it down, it doesn't jump.
            g.passed += Math.min(seconds, 1 / 30)
            const shares = [0, 1, 2, 3, 4, 5, 6, 7].map(steps => curve((g.passed - steps * g.delay) / 0.73, 0.64, 0.09, 0.12, 1))
            const at = g.page + (g.to - g.page) * shares[0]
            const isDone = shares[7] === 1
            lags = isDone ? [] : g.rows.map((from, i) => at - (from + (g.to - from) * shares[Math.min(7, Math.max(0, i - g.held + 1))]))
            if (g.movesPage) page.contentY = at
            if (isDone) glide = null
        }
        if (way) {
            const w = way, to = goal()
            w.passed += seconds
            w.goal += (to - w.goal) * (1 - Math.exp(-seconds * 9))
            const share = Math.min(1, w.passed / w.length)
            const isDone = share === 1 && Math.abs(to - w.goal) <= 0.4
            page.contentY = isDone ? to : w.from + (w.goal - w.from) * curve(share, 0.45, 0, 0.15, 1)
            if (isDone) way = null
        }
        if (aim >= 0) {
            const rest = aim - page.contentY
            page.contentY = Math.abs(rest) < 0.5 ? aim : page.contentY + rest * (1 - Math.exp(-seconds / 0.06))
            if (page.contentY === aim) aim = -1
        }
    }

    FrameAnimation { running: root.visible && (root.glide !== null || root.way !== null || root.aim >= 0); onTriggered: root.move(frameTime) }
    FrameAnimation { running: root.visible && root.isThere && !root.isStill && Now.runs; onTriggered: root.look_() }
    // A far jump: out, and in again at the new place.
    SequentialAnimation {
        id: swap
        property bool isIn: false
        PropertyAction { target: swap; property: "isIn"; value: false }
        NumberAnimation { target: root; property: "opacity"; to: 0; duration: 80; easing.type: Easing.InQuad }
        ScriptAction { script: root.settle() }
        PropertyAction { target: swap; property: "isIn"; value: true }
        NumberAnimation { target: root; property: "opacity"; to: 1; duration: 140; easing.type: Easing.OutQuad }
    }
    NumberAnimation { id: appear; target: root; property: "opacity"; from: 0; to: 1; duration: 260; easing.type: Easing.OutQuad }
    Connections {
        target: Now
        function onToldAtChanged() { if (root.visible) root.look_() }
    }
    Timer { id: rest; interval: 5500; onTriggered: page.moving ? restart() : root.comeBack() }

    Item {
        anchors.fill: parent
        layer.enabled: true
        layer.effect: ShaderEffect {
            property vector2d size: Qt.vector2d(width, height)
            fragmentShader: "../shaders/lyrics.frag.qsb"
        }
        Flickable {
            id: page
            anchors.fill: parent
            contentWidth: width
            // The last row can come up to `middle`.
            contentHeight: root.isStill ? column.y + column.height + 130 : height + 80 + (rows.count > 0 ? rows.itemAt(rows.count - 1)?.y ?? 0 : 0)
            // The wheel and the touchpad; a press is for the line under it.
            acceptedButtons: Qt.NoButton
            boundsBehavior: Flickable.StopAtBounds
            interactive: root.isThere
            onMovementStarted: { root.aim = -1; root.take() }
            onContentYChanged: if (root.isManual) rest.restart()

            // The mouse's wheel: 120 points a notch, soft at the end. On Linux nothing says how a swipe on the touchpad
            // goes on after the fingers lift: it glides on from here.
            WheelHandler {
                property var steps: []
                acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                onWheel: event => {
                    event.accepted = event.phase === Qt.NoScrollPhase
                    if (event.accepted) {
                        root.wheel(event.angleDelta.y / 120)
                    } else if (event.phase === Qt.ScrollBegin) {
                        page.cancelFlick()
                        steps = []
                    } else if (event.phase === Qt.ScrollUpdate) {
                        steps = [...steps.slice(-20), { at: Date.now(), way: event.pixelDelta.y }]
                    } else if (event.phase === Qt.ScrollEnd) {
                        const last = steps.filter(s => Date.now() - s.at < 90)
                        steps = []
                        if (last.length < 3) return
                        const speed = last.slice(1).reduce((sum, s) => sum + s.way, 0) / Math.max(1, last[last.length - 1].at - last[0].at) * 1000
                        if (Math.abs(speed) > 150) Qt.callLater(() => page.flick(0, speed))
                    }
                }
            }

            Column {
                id: column
                x: 12
                y: root.isStill ? Math.min(110, root.middle) : root.middle + 80
                width: page.width - 12 - 56
                spacing: root.size * 0.95
                // Its place follows the rows, also when a new width breaks them differently.
                onHeightChanged: root.glide ? root.follow() : root.place()
                Repeater {
                    id: rows
                    model: root.isThere ? root.lyrics.rows : []
                    LyricsRow {
                        id: line
                        required property int index
                        required property var modelData
                        row: modelData
                        isStill: root.isStill
                        isJump: root.isJump
                        // After a jump while paused mpv says up to 0.2 s less, its buffer.
                        until: (root.lyrics.rows[index + 1]?.start ?? 0) - (Now.runs ? 0 : 0.3)
                        isByLine: root.lyrics.byLine ?? false
                        size: root.size
                        // Only the rows round the held one follow the clock; the rest are over or still to come.
                        time: index < root.held - 3 ? 1e9 : index > root.held + 4 ? -1 : root.time
                        width: column.width
                        transform: Translate { y: root.lags[line.index] ?? 0 }
                        TapHandler { enabled: !root.isStill && !line.isGap; gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: root.go(line.index) }
                    }
                }
                Label {
                    visible: root.isThere
                    text: "Lyrics from " + (root.lyrics.credit ?? "")
                    color: "#80ffffff"
                    font.pixelSize: 14
                    transform: Translate { y: root.lags[rows.count] ?? 0 }
                }
            }
        }
    }

    Label {
        x: 12
        y: root.height * 0.38
        visible: !root.isThere && Now.hasSong && root.lyrics.status !== "loading"
        text: root.lyrics.status === "failed" ? "The lyrics didn’t load." : "No lyrics for this song"
        color: "#99ffffff"
        font.pixelSize: 17
    }
}
