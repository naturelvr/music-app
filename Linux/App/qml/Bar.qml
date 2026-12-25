import QtQuick
import VelaWindow

/// The player along the bottom.
Rectangle {
    id: root
    property bool isQueueOpen: false
    signal opened
    signal queuePressed
    readonly property bool hasSong: Now.hasSong

    height: 66
    radius: 14
    color: "#121416"

    // The cover and the name open the big player.
    Item {
        x: 8
        y: 8
        width: 50
        height: 50
        Picture {
            anchors.fill: parent
            corners: Qt.vector4d(8, 8, 8, 8)
            keepsOld: true
            addresses: Now.covers
        }
        Accessible.role: Accessible.Button
        Accessible.name: "Open the player"
        Accessible.onPressAction: root.opened()
        HoverHandler { enabled: root.hasSong; cursorShape: Qt.PointingHandCursor }
        TapHandler { enabled: root.hasSong; gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: root.opened() }
    }
    SongName {
        x: 70
        y: 13
        width: star.visible ? 154 : 190
        height: 20
        text: Now.title
        font.pixelSize: 15
        HoverHandler { enabled: root.hasSong; cursorShape: Qt.PointingHandCursor }
        TapHandler { enabled: root.hasSong; gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: root.opened() }
    }
    Icon {
        id: star
        readonly property bool isLiked: Mine.likes[Now.song] ?? false
        name: isLiked ? "starfill" : "star"; size: 18; ratio: 1.05; x: 243; y: 24.5; colour: "white"
        visible: root.hasSong && (isLiked || Mine.canChange)
        Accessible.role: Accessible.Button
        Accessible.name: isLiked ? "Remove from Liked Songs" : "Add to Liked Songs"
        Accessible.onPressAction: Pop.like(Now.song)
        MouseArea { cursorShape: Qt.PointingHandCursor; anchors.fill: parent; anchors.margins: -8; enabled: Mine.canChange; onClicked: Pop.like(Now.song) }
    }
    IconButton {
        id: dots
        x: star.visible ? 268 : 236
        y: 17
        visible: root.hasSong
        icon: "more"; size: 17; ratio: 4.8; label: "More"
        onClicked: Pop.playing(dots)
    }
    Label {
        x: 70
        y: 35
        width: 154
        height: 16
        verticalAlignment: Text.AlignVCenter
        elide: Text.ElideRight
        text: Now.artist
        color: "#99f4f6f7"
        font.pixelSize: 13
    }

    Item {
        id: middle
        x: Math.round(parent.width / 2) - 232
        width: 464
        height: 66
        enabled: root.hasSong
        opacity: root.hasSong ? 1 : 0.4
        // Dimmed as one picture, not shape by shape.
        layer.enabled: !root.hasSong

        component Way: IconButton { y: 9 }
        Way {
            x: 232 - 79 - 16
            icon: "shuffle"; size: 17; ratio: 1.269; label: "Shuffle"
            colour: Now.isShuffled ? Now.highlight : "#99f4f6f7"
            hoverColour: Now.isShuffled ? Now.highlight : "#f4f6f7"
            onClicked: vela.shuffle()
        }
        Way { x: 232 - 41 - 16; icon: "previous"; size: 21; ratio: 1.667; label: "Previous"; colour: "#bff4f6f7"; onClicked: vela.previous() }
        Rectangle {
            x: 232 - 17
            y: 8
            width: 34
            height: 34
            radius: 17
            color: Now.highlight
            scale: playHover.hovered ? 1.06 : 1
            Behavior on scale { NumberAnimation { duration: 150; easing.type: Easing.OutQuad } }
            Accessible.role: Accessible.Button
            Accessible.name: Now.problem ? "Try again" : Now.isPlaying ? "Pause" : "Play"
            Accessible.onPressAction: Now.toggle()
            PlayIcon { anchors.centerIn: parent; colour: Now.ink; visible: Now.problem === "" }
            Icon { name: "retry"; size: 14; ratio: 0.822; anchors.centerIn: parent; colour: Now.ink; visible: Now.problem !== "" }
            HoverHandler { id: playHover; cursorShape: Qt.PointingHandCursor }
            TapHandler { gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: Now.toggle() }
        }
        Way { x: 232 + 41 - 16; icon: "next"; size: 21; ratio: 1.667; label: "Next"; colour: "#bff4f6f7"; onClicked: vela.next() }
        Way {
            x: 232 + 80 - 16
            icon: Now.repeats === "one" ? "repeat1" : "repeat"; size: 17; ratio: 1.189
            label: Now.repeats === "one" ? "Repeat: one song" : "Repeat: " + Now.repeats
            colour: Now.repeats === "off" ? "#99f4f6f7" : Now.highlight
            hoverColour: Now.repeats === "off" ? "#f4f6f7" : Now.highlight
            onClicked: vela.repeats()
        }

        component Time: Label {
            y: 42
            width: 30
            height: 18
            verticalAlignment: Text.AlignVCenter
            visible: root.hasSong && Now.problem === ""
            color: "#99f4f6f7"
            font.pixelSize: 12
            font.features: { "tnum": 1 }
        }
        Time { horizontalAlignment: Text.AlignRight; text: Now.time(line.isHeld ? line.shown * Now.length : Now.position) }
        TimeLine {
            id: line
            x: 38
            y: 42
            width: 388
            visible: Now.problem === ""
            value: Now.fraction
            isLoading: Now.isLoading
            onDropped: part => Now.seek(part * Now.length)
        }
        Time { x: 434; text: Now.time(Now.length) }
        Label {
            y: 42
            width: parent.width
            height: 18
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            visible: Now.problem !== ""
            text: Now.problem
            color: Now.highlight
            font.pixelSize: 13
        }
    }

    component Tool: IconButton { y: 17 }
    // Another device plays.
    Label {
        anchors.right: parent.right
        anchors.rightMargin: 201
        y: 23
        width: Math.min(implicitWidth, root.width - 209 - middle.x - middle.width)
        height: 20
        verticalAlignment: Text.AlignVCenter
        elide: Text.ElideRight
        visible: Now.isAway
        text: Now.device
        color: Now.highlight
        font.pixelSize: 13
        HoverHandler { cursorShape: Qt.PointingHandCursor }
        TapHandler { gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: Pop.outputs(outputs, -125) }
    }
    Tool {
        id: outputs
        x: root.width - 199
        icon: Now.isAway ? Now.deviceKind : "output"
        size: icon === "phone" ? 10.5 : icon === "laptop" ? 20 : 17
        ratio: icon === "phone" ? 0.6 : icon === "laptop" ? 1.773 : 1.017
        colour: Now.isAway ? Now.highlight : "#b3f4f6f7"
        hoverColour: Now.isAway ? Now.highlight : "#f4f6f7"
        label: Now.isAway ? "Outputs: " + Now.device : "Outputs"
        onClicked: Pop.outputs(outputs, -125)
    }
    Tool { x: root.width - 165; icon: "queue"; size: 17; ratio: 1.431; label: "Queue"; isLit: root.isQueueOpen; onClicked: root.queuePressed() }
    Tool {
        readonly property bool isSilent: Now.isMuted || Now.volume === 0
        x: root.width - 131
        icon: isSilent ? "mute" : "volume"
        size: isSilent ? 16 : 21
        ratio: isSilent ? 0.987 : 1.382
        label: isSilent ? "Sound on" : "Mute"
        // The laptop's volume isn't the other device's.
        enabled: !Now.isAway
        opacity: enabled ? 1 : 0.35
        onClicked: vela.mute()
    }
    TimeLine {
        x: root.width - 98
        y: 24
        width: 80
        value: Now.isMuted ? 0 : Now.volume
        enabled: !Now.isAway
        opacity: enabled ? 1 : 0.35
        onMoved: part => vela.volume(part)
        WheelHandler { onWheel: event => vela.volume(Math.min(1, Math.max(0, Now.volume + event.angleDelta.y / 120 * 0.05))) }
    }
}
