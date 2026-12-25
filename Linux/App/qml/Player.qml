import QtQuick

/// The player, always there: the iPhone app's Now Playing with Glass.
Item {
    id: root
    property bool hasSong: false
    property bool isPlaying: false
    property bool isLoading: false
    property string problem: ""
    property color highlight: "#f4f6f7"
    Behavior on highlight { ColorAnimation { duration: 350 } }
    /// Which of the two layers has the cover of now.
    property int front: 0
    readonly property real corner: 12

    width: 402
    height: 800

    Connections {
        target: vela
        function onMessage(m) {
            switch (m.type) {
            case "song":
                bar.glideOn()
                names.change(m.title, m.artist, !root.hasSong)
                root.hasSong = true
                break
            case "state":
                root.isPlaying = m.playing
                root.isLoading = m.loading
                root.problem = m.problem
                break
            case "clock":
                bar.tell(m.position, m.length, m.runs)
                break
            case "cover":
                root.front = 1 - root.front
                covers.itemAt(root.front).song = m.id
                softs.itemAt(root.front).song = m.id
                root.highlight = m.id ? Qt.hsva(m.hue, m.saturation, m.brightness, 1) : "#f4f6f7"
                break
            }
        }
    }

    Rectangle {
        anchors.fill: parent
        color: "#121416"
        topRightRadius: root.corner
        bottomRightRadius: root.corner
    }

    // The blurred copy, 130 rows, of which 80 are the cover's 540 points; the window shows 800 points of it.
    Item {
        anchors.fill: parent
        clip: true
        Repeater {
            id: softs
            model: 2
            Picture {
                id: soft
                required property int index
                property string song: ""
                width: 402
                height: 800
                addresses: song ? ["image://vela/soft-" + song] : []
                // Only the upper part shows: the picture is 877.5 high.
                corners: Qt.vector4d(0, root.corner, root.corner, 0)
                opacity: index === root.front ? 1 : 0
                fragmentShader: "../shaders/soft.frag.qsb"
                property real shownRows: 800 / 877.5
                Behavior on opacity { NumberAnimation { duration: 600; easing.type: Easing.InOutQuad } }
            }
        }
    }
    Repeater {
        id: covers
        model: 2
        Picture {
            required property int index
            property string song: ""
            width: 402
            height: 540
            fadeStart: 0.74
            corners: Qt.vector4d(0, root.corner, 0, 0)
            addresses: song ? ["image://vela/cover-" + song] : []
            opacity: index === root.front ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: 600; easing.type: Easing.InOutQuad } }
        }
    }

    // No title bar: the cover moves the window.
    Item {
        width: 402
        height: 540
        DragHandler {
            target: null
            onActiveChanged: if (active) root.Window.window.startSystemMove()
        }
    }
    WindowButton { x: 326; y: 12; icon: "minimise"; ratio: 9.218; label: "Minimise"; onClicked: root.Window.window.showMinimized() }
    WindowButton { x: 362; y: 12; icon: "close"; label: "Close"; onClicked: root.Window.window.close() }

    Item {
        id: names
        property string nextTitle
        property string nextArtist
        x: 25
        y: 576
        width: 352
        height: 60
        function change(title, artist, isFirst) {
            nextTitle = title
            nextArtist = artist
            if (isFirst) show()
            else swap.restart()
        }
        function show() {
            title.text = nextTitle
            artist.text = nextArtist
        }
        SongName { id: title; width: parent.width }
        Label {
            id: artist
            y: 36
            width: parent.width
            height: 22
            verticalAlignment: Text.AlignVCenter
            elide: Text.ElideRight
            color: root.highlight
            opacity: 0.8
            font.pixelSize: 16
        }
        SequentialAnimation {
            id: swap
            NumberAnimation { target: names; property: "opacity"; to: 0; duration: 180; easing.type: Easing.InOutQuad }
            ScriptAction { script: names.show() }
            NumberAnimation { target: names; property: "opacity"; to: 1; duration: 320; easing.type: Easing.InOutQuad }
        }
    }

    ProgressBar {
        id: bar
        x: 25
        y: 635.5
        highlight: root.highlight
        isOn: root.hasSong
        isLoading: root.isLoading
        showsTimes: root.problem === ""
        onSeeked: seconds => vela.seek(seconds)
    }
    Label {
        x: 25
        y: 670
        width: 352
        height: 16
        verticalAlignment: Text.AlignVCenter
        visible: root.problem !== ""
        text: root.problem
        color: root.highlight
        font.pixelSize: 13
    }

    Item {
        y: 703
        width: parent.width
        height: 70
        enabled: root.hasSong
        opacity: root.hasSong ? 1 : 0.3
        PlayerButton {
            x: 51.5
            dips: true
            label: "Previous"
            onClicked: vela.previous()
            Icon { name: "previous"; size: 40.5; ratio: 1.778; anchors.centerIn: parent }
        }
        PlayerButton {
            x: 161
            label: root.problem ? "Try again" : root.isPlaying ? "Pause" : "Play"
            onClicked: root.toggle()
            SwapIcon { name: "pause"; size: 30.5; ratio: 0.738; shows: root.problem === "" && root.isPlaying }
            SwapIcon { name: "play"; size: 35; ratio: 0.889; anchors.horizontalCenterOffset: 2; shows: root.problem === "" && !root.isPlaying }
            SwapIcon { name: "retry"; size: 30; ratio: 0.822; shows: root.problem !== "" }
        }
        PlayerButton {
            x: 270.5
            dips: true
            label: "Next"
            onClicked: vela.next()
            Icon { name: "next"; size: 40.5; ratio: 1.778; anchors.centerIn: parent }
        }
    }

    function toggle() {
        if (!hasSong) return
        if (problem) vela.retry()
        else vela.toggle()
    }
}
