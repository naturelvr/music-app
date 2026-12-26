import QtQuick
import VelaWindow

/// "Which one is it?": up to three versions of an imported song that isn't sure, to listen to and to pick from.
Item {
    id: root
    readonly property bool isOpen: visible
    /// A row of the import's page: { place, asked, choices }
    property var what: ({})
    /// The version that plays or is loading.
    property string playing: ""
    property bool isLoading: false
    visible: false

    function open(what) {
        root.what = what
        visible = true
    }
    function close() {
        if (visible) vela.importing("listeningOver")
        visible = false
    }
    function pick(id) {
        vela.importing("pick", String(what.place), id)
        close()
    }
    Connections {
        target: vela
        function onMessage(m) {
            if (m.type !== "listening") return
            root.playing = m.id
            root.isLoading = m.isLoading
        }
    }

    Rectangle { anchors.fill: parent; color: "#88000000" }
    MouseArea { anchors.fill: parent; cursorShape: Qt.ArrowCursor; hoverEnabled: true; acceptedButtons: Qt.AllButtons; onWheel: wheel => wheel.accepted = true; onReleased: root.close() }
    Rectangle {
        anchors.centerIn: parent
        width: 560
        height: column.height + 36
        radius: 26
        color: "#f72a2b2e"
        border.width: 1
        border.color: "#1fffffff"
        MouseArea { anchors.fill: parent; cursorShape: Qt.ArrowCursor }
        Column {
            id: column
            x: 12
            y: 20
            width: 536
            PageText { x: 8; height: 20; text: "Which one is it?"; size: 17; weight: 600 }
            Item { width: 1; height: 3 }
            PageText { x: 8; width: parent.width - 16; height: 16; elide: Text.ElideRight; text: root.what.asked ?? ""; size: 13; color: "#99f4f6f7" }
            Item { width: 1; height: 10 }
            Repeater {
                model: root.what.choices ?? []
                Rectangle {
                    id: version
                    required property var modelData
                    readonly property bool isPlaying: root.playing === modelData.id
                    width: column.width
                    height: 64
                    radius: 12
                    color: over.hovered ? "#14ffffff" : "transparent"
                    Accessible.role: Accessible.Button
                    Accessible.name: modelData.title + ", " + modelData.line
                    Accessible.onPressAction: root.pick(modelData.id)
                    HoverHandler { id: over }
                    MouseArea { cursorShape: Qt.PointingHandCursor; anchors.fill: parent; onClicked: root.pick(version.modelData.id) }
                    Collage { x: 8; y: 8; width: 48; height: 48; what: ({ covers: vela.covers(version.modelData.cover, 48) }) }
                    PageText { x: 70; y: 14; width: listen.x - 84; height: 18; elide: Text.ElideRight; text: version.modelData.title; size: 14; weight: 500 }
                    PageText { x: 70; y: 32; width: listen.x - 84; height: 17; elide: Text.ElideRight; text: version.modelData.line; size: 13; color: "#9a9a9a" }
                    Rectangle {
                        id: listen
                        // As wide with either word.
                        x: parent.width - 8 - width
                        y: 17
                        width: 86
                        height: 30
                        radius: 15
                        color: listenOver.hovered ? "#464646" : "#3a3a3a"
                        Accessible.role: Accessible.Button
                        Accessible.name: words.text
                        Accessible.onPressAction: vela.importing("listen", version.modelData.id)
                        Row {
                            anchors.centerIn: parent
                            spacing: 7
                            Item {
                                width: 11
                                height: 18
                                PageIcon { name: "play"; size: 11; visible: !version.isPlaying; anchors.centerIn: parent }
                                Icon { name: "pause"; size: 9; ratio: 0.8; visible: version.isPlaying && !root.isLoading; anchors.centerIn: parent }
                                PageIcon {
                                    id: wait
                                    name: "wait"
                                    size: 12
                                    visible: version.isPlaying && root.isLoading
                                    anchors.centerIn: parent
                                    RotationAnimator on rotation { running: wait.visible; from: 0; to: 360; duration: 700; loops: Animation.Infinite }
                                }
                            }
                            PageText { id: words; height: 18; text: version.isPlaying ? "Stop" : "Listen"; size: 13; weight: 500 }
                        }
                        HoverHandler { id: listenOver }
                        MouseArea { cursorShape: Qt.PointingHandCursor; anchors.fill: parent; onClicked: vela.importing("listen", version.modelData.id) }
                    }
                }
            }
            Item { width: 1; height: 12 }
            Rectangle {
                x: 8
                width: parent.width - 16
                height: 44
                radius: 22
                color: noneOver.hovered ? "#2effffff" : "#1cffffff"
                Accessible.role: Accessible.Button
                Accessible.name: "None of these"
                Accessible.onPressAction: root.pick("")
                Label { anchors.centerIn: parent; text: "None of these"; font.pixelSize: 16; font.weight: Font.DemiBold }
                HoverHandler { id: noneOver }
                MouseArea { cursorShape: Qt.PointingHandCursor; anchors.fill: parent; onClicked: root.pick("") }
            }
        }
    }
}
