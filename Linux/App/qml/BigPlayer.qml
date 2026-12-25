import QtQuick
import VelaWindow
import QtQuick.Shapes

/// The player over the whole window: the cover on the left, lyrics or the queue on the right, the cover's colours behind.
Item {
    id: root
    /// It always opens with the lyrics; the queue takes their place and gives it back.
    property bool showsQueue: false
    property real corner: 12
    property bool isOpen: false
    /// Nothing of the window behind it shows.
    readonly property bool isCovering: isOpen && arrival.running === false
    readonly property real coverSize: Math.min(540, height - 440)
    signal closed

    visible: false
    enabled: isOpen

    function open() {
        if (isOpen) return
        showsQueue = false
        vela.outputs()
        leaving.stop()
        isOpen = true
        y = 0
        visible = true
        arrival.restart()
    }
    function close() {
        if (!isOpen) return
        isOpen = false
        arrival.complete()
        leaving.restart()
        closed()
    }

    // It comes through dark: first the columns rise, then the colours come in.
    ParallelAnimation {
        id: arrival
        NumberAnimation { target: root; property: "opacity"; from: 0; to: 1; duration: 260; easing.type: Easing.OutQuad }
        NumberAnimation { targets: [left, right]; property: "rise"; from: 64; to: 0; duration: 300; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.2, 0.8, 0.2, 1, 1, 1] }
        SequentialAnimation {
            PropertyAction { target: colours; property: "opacity"; value: 0 }
            PauseAnimation { duration: 174 }
            NumberAnimation { target: colours; property: "opacity"; to: 1; duration: 446; easing.type: Easing.OutQuad }
        }
    }
    SequentialAnimation {
        id: leaving
        NumberAnimation { target: root; property: "y"; to: root.height + 8; duration: 240; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.2, 0.75, 0.3, 1, 1, 1] }
        PropertyAction { target: root; property: "visible"; value: false }
    }

    Rectangle { anchors.fill: parent; radius: root.corner; color: "#0b0c0d" }
    // Presses don't reach the window behind it.
    MouseArea { anchors.fill: parent; cursorShape: Qt.ArrowCursor; hoverEnabled: true; onWheel: wheel => wheel.accepted = true }

    Item {
        id: colours
        anchors.fill: parent
        ShaderEffect {
            id: flow
            anchors.fill: parent
            visible: after.status === Image.Ready
            property real time: 7
            property real mixed: 1
            property real corner: root.corner
            property vector2d size: Qt.vector2d(width, height)
            // The two take turns: the picture that fades out is still there and isn't asked for again. Vela keeps only a few.
            property Image one: Image { cache: false }
            property Image two: Image { cache: false }
            property bool isTwo: false
            property Image before: isTwo ? one : two
            property Image after: isTwo ? two : one
            fragmentShader: "../shaders/flow.frag.qsb"
            function show(song) {
                const next = song ? "image://vela/soft-" + song : ""
                if (String(after.source) === next) return
                const isFirst = after.status !== Image.Ready
                if (isFirst) after.source = next
                before.source = next
                isTwo = !isTwo
                if (!isFirst && root.visible) blend.restart()
            }
            NumberAnimation { id: blend; target: flow; property: "mixed"; from: 0; to: 1; duration: 800 }
        }
        Component.onCompleted: flow.show(Now.cover)
        Connections { target: Now; function onCoverChanged() { flow.show(Now.cover) } }
        // Thirty pictures a second: the colours move slowly. They go on while the song is paused.
        Timer {
            property double last: 0
            interval: 33
            repeat: true
            running: root.visible && root.Window.window.visibility !== Window.Minimized
            onRunningChanged: last = Date.now()
            onTriggered: {
                const now = Date.now()
                flow.time += Math.min(0.1, (now - last) / 1000)
                last = now
            }
        }

        // The border: the same colours, darker, with a tab round the arrow, one round the window's buttons and one between them.
        Shape {
            id: frame
            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer
            readonly property int leftTab: 40
            readonly property int rightTab: 68
            readonly property int tall: 36
            readonly property int wide: 6
            ShapePath {
                strokeWidth: -1
                fillColor: "#59000000"
                fillRule: ShapePath.OddEvenFill
                PathSvg {
                    path: {
                        const w = root.width, h = root.height, L = frame.leftTab, R = frame.rightTab, x = tab.x, z = tab.x + tab.width, D = frame.tall, I = frame.wide
                        const q = 8, T = 14, C = 12, o = root.corner
                        const outer = o > 0 ? `M${o} 0H${w - o}A${o} ${o} 0 0 1 ${w} ${o}V${h - o}A${o} ${o} 0 0 1 ${w - o} ${h}H${o}A${o} ${o} 0 0 1 0 ${h - o}V${o}A${o} ${o} 0 0 1 ${o} 0Z`
                                            : `M0 0H${w}V${h}H0Z`
                        return outer + `M${L + q} ${I}H${x - q}A${q} ${q} 0 0 1 ${x} ${I + q}V${D - T}A${T} ${T} 0 0 0 ${x + T} ${D}H${z - T}A${T} ${T} 0 0 0 ${z} ${D - T}V${I + q}A${q} ${q} 0 0 1 ${z + q} ${I}`
                            + `H${w - R - q}A${q} ${q} 0 0 1 ${w - R} ${I + q}V${D - T}A${T} ${T} 0 0 0 ${w - R + T} ${D}H${w - I - q}`
                            + `A${q} ${q} 0 0 1 ${w - I} ${D + q}V${h - I - C}A${C} ${C} 0 0 1 ${w - I - C} ${h - I}H${I + C}A${C} ${C} 0 0 1 ${I} ${h - I - C}`
                            + `V${D + q}A${q} ${q} 0 0 1 ${I + q} ${D}H${L - T}A${T} ${T} 0 0 0 ${L} ${D - T}V${I + q}A${q} ${q} 0 0 1 ${L + q} ${I}Z`
                    }
                }
            }
        }
    }

    // No title bar: the upper edge moves the window.
    Item {
        width: parent.width
        height: 44
        DragHandler { target: null; onActiveChanged: if (active) root.Window.window.startSystemMove() }
        TapHandler { onDoubleTapped: root.Window.window.grow() }
    }

    Item {
        id: left
        property real rise: 0
        width: root.coverSize
        height: root.coverSize + 196
        x: root.width / 4 - width / 2
        y: (root.height - height) / 2 + 8 + rise

        Picture {
            id: cover
            width: root.coverSize
            height: root.coverSize
            corners: Qt.vector4d(12, 12, 12, 12)
            keepsOld: true
            addresses: Now.cover ? ["image://vela/cover-" + Now.cover] : []
        }
        NumberAnimation { id: coverIn; target: cover; property: "opacity"; from: 0; to: 1; duration: 260; easing.type: Easing.OutQuad }
        NumberAnimation { id: namesIn; target: names; property: "opacity"; from: 0; to: 1; duration: 260; easing.type: Easing.OutQuad }
        Connections {
            target: Now
            function onCoverChanged() { coverIn.restart() }
            function onSongChanged() { namesIn.restart() }
        }

        Item {
            id: names
            y: root.coverSize + 20
            width: parent.width
            readonly property bool isLiked: Mine.likes[Now.song] ?? false
            readonly property bool hasStar: isLiked || Mine.canChange
            readonly property int room: hasStar ? 84 : 44
            Icon {
                name: names.isLiked ? "starfill" : "star"; size: 23.2; ratio: 1.05; x: parent.width - 44 - width; y: 15; colour: "white"; visible: names.hasStar
                Accessible.role: Accessible.Button
                Accessible.name: names.isLiked ? "Remove from Liked Songs" : "Add to Liked Songs"
                Accessible.onPressAction: Pop.like(Now.song)
                MouseArea { cursorShape: Qt.PointingHandCursor; anchors.fill: parent; anchors.margins: -8; enabled: Mine.canChange; onClicked: Pop.like(Now.song) }
            }
            IconButton { id: dots; x: parent.width - 28; y: 10; visible: Now.hasSong; icon: "more"; size: 20; ratio: 4.8; colour: "white"; hoverColour: "white"; hoverBack: "#1fffffff"; label: "More"; onClicked: Pop.playing(dots) }
            SongName { width: parent.width - names.room; height: 32; text: Now.title; font.family: look.title; font.weight: Font.DemiBold; font.pixelSize: 26 }
            Label { y: 32; width: parent.width - names.room; height: 22; verticalAlignment: Text.AlignVCenter; elide: Text.ElideRight; text: Now.artist; color: "#c7ffffff"; font.pixelSize: 16 }
        }

        TimeLine {
            id: line
            y: root.coverSize + 84
            width: parent.width
            height: 26
            thin: 6
            thick: 8
            fill: "white"
            track: "#40ffffff"
            trackHover: "#6bffffff"
            value: Now.fraction
            isLoading: Now.isLoading
            onDropped: part => Now.seek(part * Now.length)
        }
        component Time: Label {
            y: root.coverSize + 110
            height: 16
            verticalAlignment: Text.AlignVCenter
            visible: Now.problem === ""
            color: "#b3ffffff"
            opacity: 0.65
            font.pixelSize: 13
            font.features: { "tnum": 1 }
        }
        readonly property real seconds: line.isHeld ? line.shown * Now.length : Now.position
        Time { text: Now.time(left.seconds) }
        Time { anchors.right: parent.right; text: "-" + Now.time(Now.length - Math.floor(left.seconds)) }
        Label { y: root.coverSize + 110; width: parent.width; height: 16; visible: Now.problem !== ""; text: Now.problem; font.pixelSize: 13; color: "white" }

        component Way: Item {
            id: way
            default property alias content: holder.data
            required property string label
            signal clicked
            y: root.coverSize + 134
            width: 74
            height: 62
            Accessible.role: Accessible.Button
            Accessible.name: label
            Accessible.onPressAction: clicked()
            Item { id: holder; anchors.fill: parent; scale: tap.pressed ? 0.85 : 1; Behavior on scale { NumberAnimation { duration: 200; easing.type: Easing.OutQuad } } }
            HoverHandler { cursorShape: Qt.PointingHandCursor }
            TapHandler { id: tap; gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: way.clicked() }
        }
        Way { x: left.width / 2 - 147; label: "Previous"; onClicked: vela.previous(); Icon { name: "previous"; size: 38; ratio: 1.652; colour: "white"; anchors.centerIn: parent } }
        Way {
            x: left.width / 2 - 37
            label: Now.problem ? "Try again" : Now.isPlaying ? "Pause" : "Play"
            onClicked: Now.toggle()
            PlayIcon { size: 36; anchors.centerIn: parent; visible: Now.problem === ""; scale: playHover.hovered ? 1.06 : 1; Behavior on scale { NumberAnimation { duration: 150; easing.type: Easing.OutQuad } } }
            Icon { name: "retry"; size: 26; ratio: 0.822; colour: "white"; anchors.centerIn: parent; visible: Now.problem !== "" }
            HoverHandler { id: playHover }
        }
        Way { x: left.width / 2 + 73; label: "Next"; onClicked: vela.next(); Icon { name: "next"; size: 38; ratio: 1.652; colour: "white"; anchors.centerIn: parent } }
    }

    Item {
        id: right
        property real rise: 0
        x: root.width / 2
        y: rise
        width: root.width / 2
        height: root.height
        LyricsView { width: parent.width; height: parent.height; size: root.width > 1400 ? 40 : 30; visible: !root.showsQueue }
        QueueList { showsWays: true; x: -24; y: 112; width: Math.min(600, parent.width - 16); height: parent.height - 160; visible: root.showsQueue }
    }

    // In the middle of the border: where the sound goes, and the queue.
    Row {
        id: tab
        x: Math.round((root.width - width) / 2)
        height: 36
        leftPadding: 7
        rightPadding: 7
        Rectangle {
            id: outputs
            y: 6
            width: 15 + 7 + name.width + 16
            height: 26
            radius: 8
            color: outputHover.hovered ? "#1fffffff" : "transparent"
            Accessible.role: Accessible.Button
            Accessible.name: "Outputs: " + (Now.device || Now.output)
            Accessible.onPressAction: ask()
            function ask() { Pop.outputs(outputs, outputs.width / 2 - 125, true) }
            Icon {
                name: Now.isAway ? Now.deviceKind : "output"
                size: Now.deviceKind === "phone" ? 9.5 : Now.deviceKind === "laptop" ? 17 : 15
                ratio: Now.deviceKind === "phone" ? 0.6 : Now.deviceKind === "laptop" ? 1.773 : 1.017
                x: 8 + (15 - width) / 2
                colour: Now.isAway ? Now.highlight : outputHover.hovered ? "white" : "#b8ffffff"
                anchors.verticalCenter: parent.verticalCenter
            }
            Label { id: name; x: 30; width: Math.min(130, Math.ceil(implicitWidth)); height: parent.height; verticalAlignment: Text.AlignVCenter; elide: Text.ElideRight; text: Now.device || Now.output; color: Now.isAway ? Now.highlight : "#f4f6f7"; font.pixelSize: 13 }
            HoverHandler { id: outputHover; cursorShape: Qt.PointingHandCursor }
            TapHandler { gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: outputs.ask() }
        }
        Item { width: 15; height: 36; Rectangle { x: 7; y: 12; width: 1; height: 14; color: "#2effffff" } }
        IconButton {
            y: 6
            width: 30
            height: 26
            radius: 8
            icon: "queue"; size: 16; ratio: 1.431; label: root.showsQueue ? "Lyrics" : "Queue"
            colour: "#b8ffffff"; hoverColour: "white"; hoverBack: "#1fffffff"
            isLit: root.showsQueue
            onClicked: root.showsQueue = !root.showsQueue
        }
    }

    component Corner: IconButton { y: 7; width: 26; height: 26; radius: 8; colour: "#b8ffffff"; hoverColour: "white"; hoverBack: "#1fffffff" }
    Corner { x: 8; icon: "down"; size: 11; ratio: 1.571; label: "Close the player"; onClicked: root.close() }
    Corner { x: root.width - 62; icon: "line"; size: 12; label: "Minimise"; onClicked: root.Window.window.showMinimized() }
    Corner { x: root.width - 34; icon: "cross"; size: 11; label: "Close"; onClicked: root.Window.window.close() }
}
