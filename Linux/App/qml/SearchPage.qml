import QtQuick
import VelaWindow
import QtQuick.Effects

/// The field and the songs.
Item {
    id: root
    property bool isSearching: false
    property bool isEmpty: true
    property string problem: ""
    readonly property bool isTyping: field.activeFocus

    function start() { field.forceActiveFocus() }
    function endTyping() { list.forceActiveFocus() }
    /// Somewhere in the window.
    function pressed(at) {
        if (!isTyping) return
        const place = box.mapFromItem(null, at)
        if (!box.contains(place)) endTyping()
    }
    onVisibleChanged: if (!visible) endTyping()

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
                root.isEmpty = m.isEmpty
                list.model = m.songs
                list.positionViewAtBeginning()
                break
            case "searchFailed":
                root.isSearching = false
                root.problem = m.text
                list.model = []
                break
            }
        }
    }

    Item {
        id: page
        anchors.fill: parent
        Rectangle { anchors.fill: parent; color: "#121416" }

        ListView {
            id: list
            anchors.fill: parent
            header: Item { height: 80 }
            footer: Item { height: 16 }
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            cacheBuffer: 640
            delegate: SongRow {
                isCurrent: modelData.id === Now.song
                onClicked: {
                    root.endTyping()
                    vela.play(modelData.id)
                }
            }
        }

        // Grey rows until the first songs are there. Later the old songs stay until the new ones come.
        Item {
            anchors.fill: parent
            clip: true
            visible: root.isSearching && list.count === 0
            SequentialAnimation on opacity {
                running: root.isSearching && list.count === 0
                loops: Animation.Infinite
                NumberAnimation { from: 0.55; to: 1; duration: 800; easing.type: Easing.InOutQuad }
                NumberAnimation { from: 1; to: 0.55; duration: 800; easing.type: Easing.InOutQuad }
            }
            Repeater {
                model: [150, 190, 120, 170, 140, 200, 130, 160, 180, 150, 120, 170]
                Item {
                    required property int index
                    required property real modelData
                    y: 80 + index * 64
                    Rectangle { x: 24; width: 48; height: 48; radius: 4; color: "#14ffffff" }
                    Rectangle { x: 84; y: 8; width: parent.modelData; height: 12; radius: 6; color: "#14ffffff" }
                    Rectangle { x: 84; y: 29; width: parent.modelData * 0.63; height: 10; radius: 5; color: "#14ffffff" }
                }
            }
        }
        Row {
            x: 24
            y: 80
            spacing: 8
            visible: !root.isSearching && list.count === 0 && (root.problem !== "" || !root.isEmpty)
            Label { text: root.problem || "No results found"; color: "#b3f4f6f7"; font.pixelSize: 15 }
            Label {
                visible: root.problem !== ""
                text: "Try again"
                color: "#0091ff"
                font.pixelSize: 15
                Accessible.role: Accessible.Button
                Accessible.name: text
                TapHandler { onTapped: vela.search(field.text) }
            }
        }
    }

    // The list melts into a blur under the field.
    ShaderEffectSource {
        id: strip
        sourceItem: page
        sourceRect: Qt.rect(0, 0, root.width, 104)
        width: root.width
        height: 104
        visible: false
    }
    MultiEffect {
        id: soft
        width: root.width
        height: 104
        source: strip
        autoPaddingEnabled: false
        blurEnabled: true
        blur: 1
        blurMax: 32
        visible: false
    }
    ShaderEffectSource {
        id: softStrip
        sourceItem: soft
        sourceRect: Qt.rect(0, 0, root.width, 72)
        hideSource: true
        width: root.width
        height: 72
        visible: false
    }
    ShaderEffect {
        width: root.width
        height: 72
        property var source: softStrip
        fragmentShader: "../shaders/veil.frag.qsb"
    }

    Rectangle {
        id: box
        x: 16
        y: 16
        width: parent.width - 32
        height: 32
        radius: 16
        color: "#1affffff"
        border.width: 1
        border.color: "#43ffffff" // 18% over the 10% of the field

        TextInput {
            id: field
            x: 14
            width: parent.width - 28 - (clear.visible ? 25 : 0)
            height: parent.height
            verticalAlignment: TextInput.AlignVCenter
            clip: true
            selectByMouse: true
            color: "#f4f6f7"
            selectionColor: "#0091ff"
            font.family: look.text
            font.pixelSize: 17
            font.letterSpacing: -0.43
            font.hintingPreference: Font.PreferNoHinting
            Accessible.role: Accessible.EditableText
            Accessible.name: "Search"
            HoverHandler { cursorShape: Qt.IBeamCursor }
            cursorDelegate: Rectangle {
                id: caret
                width: 2
                color: "#0091ff"
                visible: field.cursorVisible
            }
            onTextEdited: vela.search(text)
            onAccepted: root.endTyping()
            Keys.onEscapePressed: root.endTyping()
        }
        Label {
            x: 14
            height: parent.height
            verticalAlignment: Text.AlignVCenter
            visible: field.text === "" && field.preeditText === ""
            text: "Search"
            color: "#99f4f6f7"
            font.pixelSize: 17
        }
        Item {
            id: clear
            anchors.right: parent.right
            width: 45
            height: parent.height
            visible: field.text !== ""
            Accessible.role: Accessible.Button
            Accessible.name: "Clear"
            Icon { name: "clear"; ratio: 1; size: 17; opacity: 0.55; anchors.centerIn: parent }
            TapHandler {
                onTapped: {
                    field.text = ""
                    vela.search("")
                    field.forceActiveFocus()
                }
            }
        }
    }
}
