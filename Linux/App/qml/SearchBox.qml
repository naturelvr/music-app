import QtQuick
import VelaWindow
import QtQuick.Effects

/// Search, over the page: the field, and under it what was found or, before typing, what was opened last.
Item {
    id: root
    property bool isOpen: false
    property bool isSearching: false
    /// The words the rows belong to.
    property string shown: ""
    property string problem: ""
    property var found: []
    property var recents: []
    readonly property bool isAsking: field.text.trim() !== ""

    visible: opacity > 0
    enabled: isOpen
    opacity: isOpen ? 1 : 0
    Behavior on opacity { enabled: root.isOpen; NumberAnimation { duration: 140; easing.type: Easing.OutQuad } }

    function open() {
        field.text = ""
        isOpen = true
        field.forceActiveFocus()
    }
    function close() {
        isOpen = false
        field.focus = false
    }
    function press(item) {
        close()
        vela.opened(item.kind, item.id)
        if (item.kind === "song") vela.play(item.id)
        else Pop.went(item.kind, item.id, { title: item.title, covers: item.covers })
    }

    Connections {
        target: vela
        function onMessage(m) {
            switch (m.type) {
            case "searching":
                root.isSearching = true
                break
            case "results":
                root.isSearching = false
                root.problem = ""
                root.shown = m.query
                root.found = m.items
                list.positionViewAtBeginning()
                break
            case "searchFailed":
                root.isSearching = false
                root.problem = m.text
                root.found = []
                break
            case "recents":
                root.recents = m.items
                break
            }
        }
    }

    Rectangle { anchors.fill: parent; color: "#33000000" }
    MouseArea { anchors.fill: parent; cursorShape: Qt.ArrowCursor; hoverEnabled: true; acceptedButtons: Qt.AllButtons; onWheel: wheel => wheel.accepted = true; onReleased: root.close() }

    component Shadow: RectangularShadow { radius: 8; blur: 20; color: "#44000000" }
    Shadow { anchors.fill: box }
    Rectangle {
        id: box
        x: Math.round(root.width / 2) - 304
        y: 60
        width: 660
        height: 54
        radius: 8
        color: "#202020"
        MouseArea { cursorShape: Qt.IBeamCursor; anchors.fill: parent; onClicked: field.forceActiveFocus() }
        PageIcon { x: 19; y: 18; name: "search"; size: 18; colour: "#8f8f8f"; visible: !root.isSearching }
        PageIcon {
            id: wait
            x: 19
            y: 18
            name: "wait"
            size: 18
            colour: "#777777"
            visible: root.isSearching
            RotationAnimator on rotation { running: wait.visible && root.visible; from: 0; to: 360; duration: 700; loops: Animation.Infinite }
        }
        PageField {
            id: field
            x: 52
            width: 576 - 15
            height: parent.height
            hint: "Search"
            hintColour: "#8f8f8f"
            size: 16
            onTyped: vela.search(text)
        }
        Item {
            x: 623
            y: 18
            width: 18
            height: 18
            visible: field.text !== ""
            Accessible.role: Accessible.Button
            Accessible.name: "Clear"
            PageIcon { name: "clear"; size: 18; colour: clearHover.hovered ? "white" : "#9a9a9a" }
            HoverHandler { id: clearHover }
            MouseArea {
                cursorShape: Qt.PointingHandCursor
                anchors.fill: parent
                onClicked: {
                    field.text = ""
                    vela.search("")
                    field.forceActiveFocus()
                }
            }
        }
    }

    // Before typing.
    Shadow { anchors.fill: last; visible: last.visible }
    Rectangle {
        id: last
        // As many as fit, at most seven.
        readonly property int count: Math.min(7, root.recents.length, Math.floor((root.height - 122 - 40 - 12) / 70))
        visible: !root.isAsking && root.recents.length > 0
        x: box.x
        y: 122
        width: 660
        height: 40 + count * 70
        radius: 8
        color: "#202020"
        MouseArea { anchors.fill: parent; cursorShape: Qt.ArrowCursor }
        PageText { x: 21; y: 13; height: 18; text: "Recent"; size: 13; weight: 500; color: "#bdbdbd" }
        PageText {
            x: 639 - width
            y: 13
            height: 18
            text: "Clear"
            size: 13
            color: allHover.hovered ? "white" : "#8a8a8a"
            Accessible.role: Accessible.Button
            Accessible.name: "Clear recent"
            HoverHandler { id: allHover }
            MouseArea {
                cursorShape: Qt.PointingHandCursor
                anchors.fill: parent
                anchors.margins: -6
                onClicked: {
                    vela.forget("")
                    field.forceActiveFocus()
                }
            }
        }
        Repeater {
            model: root.recents.slice(0, last.count)
            Found {
                required property int index
                y: 43 + index * 70
                canLeave: true
                onDropped: {
                    vela.forget(modelData.id)
                    field.forceActiveFocus()
                }
            }
        }
    }

    // What was found.
    Shadow { anchors.fill: results; visible: results.visible }
    Rectangle {
        id: results
        visible: root.isAsking && (root.isSearching || root.shown !== "" || root.problem !== "")
        x: box.x
        y: 122
        width: 660
        height: 500
        radius: 8
        color: "#202020"
        MouseArea { anchors.fill: parent; cursorShape: Qt.ArrowCursor }
        ListView {
            id: list
            anchors.fill: parent
            clip: true
            acceptedButtons: Qt.NoButton
            boundsBehavior: Flickable.StopAtBounds
            Scroll { view: list }
            cacheBuffer: 700
            model: root.found
            header: Item { height: 15 }
            delegate: Item {
                id: place
                required property var modelData
                width: list.width
                height: 70
                Found { modelData: place.modelData }
            }
        }
        Row {
            x: 23
            y: 23
            spacing: 8
            visible: !root.isSearching && root.found.length === 0
            PageText { text: root.problem || "No results found"; color: "#a3a3a3"; size: 15 }
            PageText {
                visible: root.problem !== ""
                text: "Try again"
                color: Chosen.accent
                size: 15
                Accessible.role: Accessible.Button
                Accessible.name: text
                MouseArea { cursorShape: Qt.PointingHandCursor; anchors.fill: parent; anchors.margins: -6; onClicked: vela.search(field.text) }
            }
        }
    }

    component Found: PageRow {
        required property var modelData
        x: 15
        width: 630
        under: "#313131"
        edge: 1
        title: modelData.title
        line: modelData.line
        length: modelData.length
        covers: modelData.covers
        isRound: modelData.kind === "artist"
        isExplicit: modelData.explicit
        isLiked: modelData.kind === "song" && (Mine.likes[modelData.id] ?? false)
        isCurrent: modelData.kind === "song" && modelData.id === Now.song
        canLike: Mine.canChange && modelData.kind === "song" && !canLeave
        onLiked: Pop.like(modelData.id)
        onClicked: root.press(modelData)
        onAsked: dots => modelData.kind === "song" ? Pop.song(dots, modelData, "") : Pop.page(dots, modelData.kind, modelData.id)
    }
}
