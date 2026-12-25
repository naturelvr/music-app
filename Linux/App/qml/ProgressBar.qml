import QtQuick

/// The bar and the times under it. Dragging moves the song from where it was, a click does nothing
/// (`ProgressSlide`); at a song change the bar glides to its new place (`ProgressGlide`).
Item {
    id: root
    property color highlight: "#f4f6f7"
    property bool isLoading: false
    property bool isOn: false
    property bool showsTimes: true
    property real length: 0
    /// Seconds, as last told by the player, and when that was.
    property real toldPosition: 0
    property double toldAt: 0
    property bool runs: false
    signal seeked(real seconds)

    property real now: 0
    readonly property real live: length > 0 ? Math.min(1, Math.max(0, now / length)) : 0
    readonly property bool isHeld: finger.isHeld
    readonly property real shown: {
        if (isHeld) return finger.fraction
        const k = glide.k, z = k * k * (3 - 2 * k)
        return glide.from + (live - glide.from) * z
    }
    readonly property real seconds: isHeld ? finger.fraction * length : now

    function tell(position, songLength, isRunning) {
        toldPosition = position
        toldAt = Date.now()
        length = songLength
        runs = isRunning
        count()
    }
    function count() { now = Math.min(length, toldPosition + (runs ? (Date.now() - toldAt) / 1000 : 0)) }
    /// Another song begins: the bar goes from where it stands.
    function glideOn() {
        glide.from = shown
        glideTime.restart()
    }
    function time(t) {
        const whole = Math.max(0, Math.floor(t))
        return Math.floor(whole / 60) + ":" + String(whole % 60).padStart(2, "0")
    }

    width: 352
    height: 60
    opacity: isOn ? 1 : 0.3

    // Ten times a second is a tenth of a pixel a step: smooth, and the laptop rests in between.
    Timer {
        interval: 100
        repeat: true
        running: root.runs && root.Window.window.visibility !== Window.Minimized
        onTriggered: root.count()
        onRunningChanged: root.count()
    }
    QtObject { id: glide; property real from: 0; property real k: 1 }
    NumberAnimation { id: glideTime; target: glide; property: "k"; from: 0; to: 1; duration: 450 }

    Rectangle {
        id: track
        y: 22 - height / 2
        width: parent.width
        height: root.isHeld ? 12 : 7
        radius: height > 8 ? height / 2 : 4
        color: "#38ffffff"
        Behavior on height { NumberAnimation { duration: 200; easing.type: Easing.OutQuad } }

        Rectangle {
            width: parent.width * root.shown
            height: parent.height
            radius: Math.min(track.radius, width / 2)
            color: root.highlight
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
                NumberAnimation on x { running: root.isLoading; from: -120; to: 352; duration: 1300; loops: Animation.Infinite; easing.type: Easing.InOutQuad }
            }
        }
    }

    MouseArea {
        id: finger
        property bool isHeld: false
        property real fraction: 0
        property real start: 0
        property real touch: 0
        property real farthest: 0
        width: parent.width
        height: 44
        enabled: root.isOn && root.length > 0
        preventStealing: true
        onPressed: mouse => {
            start = fraction = root.live
            touch = mouse.x
            farthest = 0
            isHeld = true
        }
        onPositionChanged: mouse => {
            if (!isHeld) return
            farthest = Math.max(farthest, Math.abs(mouse.x - touch))
            fraction = Math.min(1, Math.max(0, start + (mouse.x - touch) / width))
        }
        onReleased: {
            if (isHeld && farthest >= 3) {
                root.now = root.toldPosition = fraction * root.length
                root.toldAt = Date.now()
                root.seeked(fraction * root.length)
            }
            isHeld = false
        }
        onCanceled: isHeld = false
    }

    component Time: Label {
        y: 34.5
        height: 16
        verticalAlignment: Text.AlignVCenter
        visible: root.isOn && root.showsTimes
        color: root.highlight
        opacity: root.isHeld ? 1 : 0.65
        font.pixelSize: 13
        font.features: { "tnum": 1 }
        Behavior on opacity { NumberAnimation { duration: 150 } }
    }
    Time { text: root.time(root.seconds) }
    Time { anchors.right: parent.right; text: "-" + root.time(root.length - Math.floor(root.seconds)) }
}
