import QtQuick
import VelaWindow

/// The songs that come next, with shuffle, repeat and the bin on top. A song moves by dragging it.
Item {
    id: root
    /// The big player has no other place for shuffle and repeat.
    property bool showsWays: false

    Label { x: 18; y: 9; height: 20; verticalAlignment: Text.AlignVCenter; text: "Queue"; font.pixelSize: 16; font.weight: Font.DemiBold }
    Label { x: 18; y: 29; height: 16; verticalAlignment: Text.AlignVCenter; text: list.count + (list.count === 1 ? " song" : " songs"); color: "#8cf4f6f7"; font.pixelSize: 13 }
    IconButton {
        visible: root.showsWays
        x: root.width - 95 - 34; y: 11; icon: "shuffle"; size: 17; ratio: 1.269; label: "Shuffle"
        colour: Now.isShuffled ? Now.highlight : "#74f4f6f7"; hoverColour: Now.isShuffled ? Now.highlight : "#f4f6f7"
        onClicked: vela.shuffle()
    }
    IconButton {
        visible: root.showsWays
        x: root.width - 57 - 34; y: 11; icon: Now.repeats === "one" ? "repeat1" : "repeat"; size: 17; ratio: 1.189
        label: Now.repeats === "one" ? "Repeat: one song" : "Repeat: " + Now.repeats
        colour: Now.repeats === "off" ? "#74f4f6f7" : Now.highlight; hoverColour: Now.repeats === "off" ? "#f4f6f7" : Now.highlight
        onClicked: vela.repeats()
    }
    IconButton { x: root.width - 19 - 34; y: 11; icon: "trash"; size: 14.4; ratio: 0.857; label: "Clear queue"; colour: "#74f4f6f7"; enabled: list.count > 0; opacity: enabled ? 1 : 0.4; onClicked: vela.clear() }
    Label { x: 18; y: 88; visible: list.count === 0; text: "Nothing next."; color: "#99f4f6f7"; font.pixelSize: 14 }

    ListView {
        id: list
        /// The place of the row that is held, and where it would go.
        property int held: -1
        property int goal: -1
        property real dragged: 0
        /// Rows take their new places at once: they are there already.
        property bool isQuiet: false
        y: 62
        width: parent.width
        height: parent.height - 62
        clip: true
        model: Now.queue
        boundsBehavior: Flickable.StopAtBounds
        Scroll { view: list; enabled: list.held < 0; onEnabledChanged: stop() }
        interactive: held < 0
        cacheBuffer: 680
        // Only the wheel scrolls: a press that moves holds the song.
        flickableDirection: Flickable.VerticalFlick
        acceptedButtons: Qt.NoButton
        move: Transition { enabled: !list.isQuiet; NumberAnimation { property: "y"; duration: 180; easing.type: Easing.OutCubic } }
        displaced: Transition { enabled: !list.isQuiet; NumberAnimation { property: "y"; duration: 180; easing.type: Easing.OutCubic } }
        footer: Item { height: 8 }

        layer.enabled: contentY > 0 || contentHeight > height
        layer.effect: ShaderEffect {
            property real upper: Math.min(20, list.contentY)
            property real lower: 24
            property real tall: height
            fragmentShader: "../shaders/fade.frag.qsb"
        }

        delegate: Item {
            id: row
            required property int index
            required property string entry
            required property string title
            required property string artist
            required property string cover
            required property string spare
            readonly property bool isHeld: list.held === index
            width: list.width
            height: 68
            z: isHeld ? 1 : 0

            function menu(x, y) {
                Pop.menu([{ icon: "play", ratio: 0.889, text: "Play", run: () => vela.jump(entry) },
                          { icon: "minuscircle", ratio: 1, text: "Remove from Queue", run: () => vela.remove(entry) }], x, y, 250)
            }

            Item {
                id: body
                width: parent.width
                height: parent.height
                readonly property real away: {
                    if (list.held < 0 || row.isHeld) return 0
                    if (row.index > list.held && row.index <= list.goal) return -68
                    return row.index < list.held && row.index >= list.goal ? 68 : 0
                }
                y: row.isHeld ? list.dragged : away
                Behavior on y { enabled: !list.isQuiet && !row.isHeld; NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

                Rectangle {
                    x: 12
                    width: parent.width - 24
                    height: parent.height
                    radius: 12
                    color: row.isHeld ? "#26272a" : "#17ffffff"
                    visible: row.isHeld || list.held < 0 && area.containsMouse
                }
                Picture { x: 24; y: 10; width: 48; height: 48; corners: Qt.vector4d(8, 8, 8, 8); addresses: [row.cover, row.spare].filter(a => a) }
                Label { x: 88; y: 14; width: parent.width - 152; height: 21; verticalAlignment: Text.AlignVCenter; elide: Text.ElideRight; text: row.title; font.pixelSize: 16 }
                Label { x: 88; y: 36; width: parent.width - 152; height: 18; verticalAlignment: Text.AlignVCenter; elide: Text.ElideRight; text: row.artist; color: "#99f4f6f7"; font.pixelSize: 14 }
            }
            MouseArea {
                cursorShape: Qt.PointingHandCursor
                id: area
                property real from: 0
                function place(mouse) { return mapToItem(list, 0, mouse.y).y + list.contentY }
                anchors.fill: parent
                hoverEnabled: true
                preventStealing: true
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                Accessible.role: Accessible.Button
                Accessible.name: row.title + ", " + row.artist
                Accessible.onPressAction: vela.jump(row.entry)
                onPressed: mouse => {
                    stopsClick = false
                    from = place(mouse)
                    if (mouse.button === Qt.RightButton) {
                        const at = mapToItem(null, mouse.x, mouse.y)
                        row.menu(at.x, at.y)
                    }
                }
                onPositionChanged: mouse => {
                    if (!(mouse.buttons & Qt.LeftButton)) return
                    const way = place(mouse) - from
                    if (list.held < 0) {
                        if (Math.abs(way) < 5) return
                        list.held = row.index
                    }
                    list.dragged = way
                    list.goal = Math.max(0, Math.min(list.count - 1, row.index + Math.round(way / 68)))
                }
                onReleased: {
                    if (list.held < 0) return
                    const goal = list.goal, from = row.index, entry = row.entry
                    stopsClick = true
                    list.isQuiet = true
                    list.release()
                    if (goal !== from) {
                        Now.queue.move(from, goal, 1)
                        vela.move(entry, goal)
                    }
                    list.forceLayout()
                    list.isQuiet = false
                }
                onCanceled: list.release()
                property bool stopsClick: false
                onClicked: mouse => {
                    if (mouse.button === Qt.LeftButton && !stopsClick) vela.jump(row.entry)
                    stopsClick = false
                }
            }
            IconButton {
                id: dots
                x: parent.width - 17 - 34
                y: 18
                icon: "more"; size: 15; ratio: 4.8; turn: 90; label: "More"
                colour: "#99f4f6f7"
                visible: !row.isHeld
                onClicked: {
                    const at = mapToItem(null, 0, height)
                    row.menu(at.x - 216, at.y)
                }
            }
        }
        function release() {
            held = -1
            goal = -1
            dragged = 0
        }
    }
    // A song held at the edge scrolls the list.
    Timer {
        interval: 16
        repeat: true
        running: list.held >= 0
        onTriggered: {
            const row = list.held * 68 - list.contentY + list.dragged
            const step = row < 0 ? -8 : row > list.height - 68 ? 8 : 0
            const to = Math.max(0, Math.min(list.contentHeight - list.height, list.contentY + step))
            if (step === 0 || to === list.contentY) return
            list.dragged += to - list.contentY
            list.contentY = to
            list.goal = Math.max(0, Math.min(list.count - 1, list.held + Math.round(list.dragged / 68)))
        }
    }
}
