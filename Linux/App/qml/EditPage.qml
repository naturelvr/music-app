import QtQuick
import VelaWindow

/// Edit playlist: songs out, and another order. Nothing changes until Save.
Item {
    id: root
    required property string page
    required property var known
    readonly property real high: 57.6
    /// The songs it was opened with.
    property var songs: []
    property bool isLoading: true
    property bool isChanged: false
    signal finished

    Component.onCompleted: vela.open("mine", page)
    Connections {
        target: vela
        enabled: root.isLoading
        function onMessage(m) {
            if (m.name !== "mine:" + root.page) return
            if (m.type === "pageFailed") return root.finished()
            if (m.type !== "page") return
            root.isLoading = false
            root.songs = m.songs
            rows.append(m.songs.map((_, i) => ({ at: i })))
        }
    }
    function save() {
        const order = []
        for (let i = 0; i < rows.count; i++) order.push(songs[rows.get(i).at].id)
        vela.change("order", page, songs.map(song => song.id).join("\n"), order.join("\n"))
        finished()
    }

    // MARK: Moving a song

    property int held: -1
    property int target: -1
    /// The held row's place in the list.
    property real carried: 0

    ListModel { id: rows }
    component Song: Item {
        id: row
        property var song: ({ title: "", artist: "", covers: [] })
        signal dropped
        height: root.high
        Rectangle {
            x: 16
            width: 22
            height: 22
            radius: 11
            color: "#47f4f6f7"
            anchors.verticalCenter: parent.verticalCenter
            Accessible.role: Accessible.Button
            Accessible.name: "Remove " + row.song.title
            Accessible.onPressAction: row.dropped()
            Icon { name: "minus"; size: 10.8; ratio: 5.4; anchors.centerIn: parent }
            MouseArea { cursorShape: Qt.PointingHandCursor; anchors.fill: parent; anchors.margins: -10; onClicked: row.dropped() }
        }
        Picture { x: 50; y: (parent.height - 48) / 2; width: 48; height: 48; corners: Qt.vector4d(4, 4, 4, 4); addresses: row.song.covers }
        Label { x: 110; y: parent.height / 2 - 19; width: parent.width - x - 58; height: 20; verticalAlignment: Text.AlignVCenter; elide: Text.ElideRight; text: row.song.title; font.pixelSize: 16 }
        Label { x: 110; y: parent.height / 2 + 1; width: parent.width - x - 58; height: 18; verticalAlignment: Text.AlignVCenter; elide: Text.ElideRight; text: row.song.artist; color: "#b3f4f6f7"; font.pixelSize: 14 }
        Column {
            x: parent.width - 24 - 22
            anchors.verticalCenter: parent.verticalCenter
            spacing: 4.4
            opacity: 0.45
            Repeater { model: 3; Rectangle { width: 22; height: 1.4; color: "white" } }
        }
    }
    ListView {
        id: list
        y: 60
        width: parent.width
        height: parent.height - y
        topMargin: 16
        bottomMargin: 16
        clip: true
        acceptedButtons: Qt.NoButton
        boundsBehavior: Flickable.StopAtBounds
        currentIndex: -1
        cacheBuffer: 600
        model: rows
        Scroll { view: list }
        delegate: Song {
            id: row
            required property int index
            required property int at
            width: list.width
            song: root.songs[at]
            opacity: index === root.held ? 0 : 1
            transform: Translate {
                y: root.held < 0 ? 0 : row.index > root.held && row.index <= root.target ? -root.high : row.index < root.held && row.index >= root.target ? root.high : 0
                Behavior on y { enabled: root.held >= 0; NumberAnimation { duration: 180; easing.type: Easing.InOutQuad } }
            }
            onDropped: {
                root.isChanged = true
                rows.remove(index)
            }
        }
        Rectangle {
            parent: list.contentItem
            z: 2
            visible: root.held >= 0
            y: root.carried
            width: list.width
            height: root.high
            radius: 9
            color: "#1d2023"
            Song { width: parent.width; song: root.held >= 0 && root.held < rows.count ? root.songs[rows.get(root.held).at] : { title: "", artist: "", covers: [] } }
        }
    }
    MouseArea {
        id: grip
        /// Where in the row it was taken.
        property real taken: 0
        anchors.right: list.right
        anchors.top: list.top
        anchors.bottom: list.bottom
        width: 60
        cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
        function follow() {
            root.carried = mouseY + list.contentY - taken
            root.target = Math.max(0, Math.min(rows.count - 1, Math.round(root.carried / root.high)))
        }
        onPressed: mouse => {
            const place = Math.floor((mouse.y + list.contentY) / root.high)
            if (place < 0 || place >= rows.count) return mouse.accepted = false
            taken = mouse.y + list.contentY - place * root.high
            root.target = place
            root.held = place
            follow()
        }
        onPositionChanged: if (root.held >= 0) follow()
        onReleased: {
            const from = root.held, to = root.target
            root.held = -1
            if (from < 0 || from === to) return
            root.isChanged = true
            rows.move(from, to, 1)
        }
        onCanceled: root.held = -1
        // Held near an end, the list goes on.
        Timer {
            interval: 16
            repeat: true
            running: root.held >= 0
            onTriggered: {
                const near = 50, step = grip.mouseY < near ? -8 : grip.mouseY > grip.height - near ? 8 : 0
                const top = -list.topMargin, end = Math.max(top, list.contentHeight + list.bottomMargin - list.height)
                const to = Math.max(top, Math.min(end, list.contentY + step))
                if (!step || to === list.contentY) return
                list.contentY = to
                grip.follow()
            }
        }
    }

    Label { y: 16; width: parent.width; height: 34; horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter; text: "Edit playlist"; font.pixelSize: 17; font.weight: Font.DemiBold }
    component Answer: Rectangle {
        id: answer
        property alias text: words.text
        signal clicked
        y: 16
        width: words.implicitWidth + 34
        height: 34
        radius: 17
        color: over.hovered ? "#26ffffff" : "#1affffff"
        border.width: 1
        border.color: "#2effffff"
        opacity: enabled ? 1 : 0.45
        Accessible.role: Accessible.Button
        Accessible.name: text
        Accessible.onPressAction: clicked()
        Label { id: words; anchors.centerIn: parent; font.pixelSize: 14; font.weight: Font.DemiBold }
        HoverHandler { id: over }
        MouseArea { cursorShape: Qt.PointingHandCursor; anchors.fill: parent; onClicked: answer.clicked() }
    }
    Answer { x: 16; text: "Cancel"; onClicked: root.finished() }
    Answer { x: parent.width - 16 - width; text: "Save"; enabled: root.isChanged; onClicked: root.save() }
}
