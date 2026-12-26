import QtQuick
import VelaWindow

/// Home: what was played last, the mixes and what plays on repeat; new releases until there are mixes.
Flickable {
    id: root
    readonly property var home: Mine.home ?? ({ recent: [], mixes: [], onRepeat: [], start: [], releases: [], isMaking: false, isLoading: false, isEmpty: false, problem: "" })
    readonly property real side: Window.width > 1400 ? 184 : 160
    contentWidth: width
    contentHeight: column.height + 24
    acceptedButtons: Qt.NoButton
    boundsBehavior: Flickable.StopAtBounds
    Scroll { view: root }

    component Heading: Label {
        property bool isFirst: false
        x: 24
        height: (isFirst ? 22 : 34) + 24
        verticalAlignment: Text.AlignBottom
        font.family: look.title
        font.weight: Font.DemiBold
        font.pixelSize: 20
        font.letterSpacing: 0.38
    }
    /// A row of covers, dragged sideways.
    component Covers: ListView {
        id: covers
        property var items: []
        signal chosen(var item)
        width: root.width
        height: root.side + 10 + 19 + 1 + 17
        orientation: ListView.Horizontal
        spacing: 16
        leftMargin: 24
        rightMargin: 24
        boundsBehavior: Flickable.StopAtBounds
        cacheBuffer: 600
        currentIndex: -1
        model: items
        Scroll { view: covers; isSideways: true }
        delegate: Item {
            id: item
            required property var modelData
            readonly property bool isCurrent: modelData.ids?.includes(Now.song) ?? false
            readonly property string line: modelData.line ?? ""
            width: root.side
            height: covers.height
            Accessible.role: Accessible.Button
            Accessible.name: modelData.title + ", " + line
            Accessible.onPressAction: covers.chosen(modelData)
            scale: press.pressed ? 0.96 : 1
            Behavior on scale { NumberAnimation { duration: 120 } }
            Collage { width: root.side; height: root.side; corner: 10; what: item.modelData }
            Label { y: root.side + 10; width: parent.width; height: 19; verticalAlignment: Text.AlignVCenter; elide: Text.ElideRight; text: item.modelData.title; font.pixelSize: 15; font.weight: Font.Medium; color: item.isCurrent ? Chosen.accent : "#f4f6f7" }
            Label { y: root.side + 30; width: parent.width; height: 17; verticalAlignment: Text.AlignVCenter; elide: Text.ElideRight; text: item.line; font.pixelSize: 13; color: "#9ef4f6f7" }
            MouseArea {
                cursorShape: Qt.PointingHandCursor
                id: press
                anchors.fill: parent
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                onClicked: mouse => {
                    if (mouse.button === Qt.LeftButton) return covers.chosen(item.modelData)
                    const at = Qt.point(mouse.x, mouse.y), kind = item.modelData.kind ?? covers.kind
                    if (kind === "song") Pop.songAt(item, at, item.modelData)
                    else Pop.pageAt(item, at, kind, item.modelData.id)
                }
            }
        }
        property string kind: ""
    }
    /// Grey covers while the first mixes are being made.
    component Coming: Row {
        x: 24
        spacing: 16
        height: root.side + 47
        SequentialAnimation on opacity {
            loops: Animation.Infinite
            running: parent.visible && root.visible
            NumberAnimation { from: 0.55; to: 1; duration: 800; easing.type: Easing.InOutQuad }
            NumberAnimation { from: 1; to: 0.55; duration: 800; easing.type: Easing.InOutQuad }
        }
        Repeater { model: 7; Rectangle { width: root.side; height: root.side; radius: 10; color: "#14ffffff" } }
    }
    component Gap: Item { width: 1; height: 14 }

    Column {
        id: column
        width: root.width
        topPadding: 20
        Label { x: 24; height: 44; verticalAlignment: Text.AlignVCenter; text: "Home"; font.family: look.title; font.weight: Font.Bold; font.pixelSize: 30 }

        Heading { visible: root.home.recent.length > 0; isFirst: true; text: "Recently played" }
        Gap { visible: root.home.recent.length > 0 }
        Covers { visible: root.home.recent.length > 0; items: root.home.recent; onChosen: song => vela.play(song.id) }

        Heading { visible: root.home.mixes.length > 0 || root.home.isMaking; isFirst: root.home.recent.length === 0; text: "Mixes" }
        Gap { visible: root.home.mixes.length > 0 || root.home.isMaking }
        Covers { visible: root.home.mixes.length > 0; kind: "mix"; items: root.home.mixes; onChosen: mix => Pop.went("mix", mix.id, mix) }
        Coming { visible: root.home.mixes.length === 0 && root.home.isMaking }

        Heading { visible: list.count > 0; isFirst: root.home.recent.length === 0 && root.home.mixes.length === 0; text: root.home.onRepeat.length > 0 ? "On repeat" : "Start with these" }
        Gap { visible: list.count > 0 }
        Grid {
            width: parent.width
            columns: root.width > 640 ? 2 : 1
            visible: list.count > 0
            Repeater {
                id: list
                model: root.home.onRepeat.length > 0 ? root.home.onRepeat : root.home.start
                Item {
                    id: row
                    required property var modelData
                    width: root.width / parent.columns
                    height: 64
                    Accessible.role: Accessible.Button
                    Accessible.name: modelData.title + ", " + modelData.line
                    Accessible.onPressAction: vela.play(modelData.id)
                    Rectangle { x: 16; width: parent.width - 32; height: 64; radius: 12; color: "#14ffffff"; visible: rowHover.hovered }
                    Collage { x: 24; y: 8; width: 48; height: 48; what: row.modelData }
                    Label { x: 86; y: 11; width: parent.width - 110; height: 21; verticalAlignment: Text.AlignVCenter; elide: Text.ElideRight; text: row.modelData.title; font.pixelSize: 16; color: row.modelData.ids.includes(Now.song) ? Chosen.accent : "#f4f6f7" }
                    Label { x: 86; y: 33; width: parent.width - 110; height: 18; verticalAlignment: Text.AlignVCenter; elide: Text.ElideRight; text: row.modelData.line; font.pixelSize: 14; color: "#b3f4f6f7" }
                    HoverHandler { id: rowHover }
                    MouseArea {
                        cursorShape: Qt.PointingHandCursor
                        anchors.fill: parent
                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                        onClicked: mouse => mouse.button === Qt.LeftButton ? vela.play(row.modelData.id) : Pop.songAt(row, Qt.point(mouse.x, mouse.y), row.modelData)
                    }
                }
            }
        }

        Heading { visible: root.home.releases.length > 0 || root.home.isLoading; isFirst: root.home.recent.length === 0; text: "New releases" }
        Gap { visible: root.home.releases.length > 0 || root.home.isLoading }
        Covers { visible: root.home.releases.length > 0; kind: "album"; items: root.home.releases; onChosen: album => Pop.went("album", album.id, album) }
        Coming { visible: root.home.isLoading }
        Item { width: 1; height: root.home.releases.length > 0 || root.home.isLoading ? 62 : 170; visible: first.visible }
        EmptyBlock {
            id: first
            visible: root.home.isEmpty && root.home.problem === ""
            title: "Make Home yours"
            text: "Pick a few artists and get mixes made from them. Playing something works too."
            button: "Pick artists"
            onClicked: Pop.artistsAsked()
        }
        PageProblem { x: 16; visible: problem !== ""; problem: root.home.problem; onAgain: vela.homeAgain() }
    }
}
