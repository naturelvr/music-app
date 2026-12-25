import QtQuick
import QtQuick.Dialogs
import VelaWindow

/// Name & details of a playlist.
Item {
    id: root
    readonly property bool isOpen: visible
    property string playlist: ""
    /// { covers, grid } of the library
    property var what: ({})
    /// A photo that was picked just now.
    property string photo: ""
    readonly property bool canSave: name.text.trim() !== ""
    visible: false

    function open(id) {
        const item = Mine.items.find(item => item.kind === "mine" && item.id === id), list = Mine.lists.find(list => list.id === id)
        if (!item || !list) return
        playlist = id
        what = item
        photo = ""
        name.text = list.name
        about.text = list.about
        visible = true
        name.forceActiveFocus()
        name.cursorPosition = name.text.length
    }
    function close() {
        name.focus = false
        about.focus = false
        visible = false
    }
    function save() {
        if (!canSave) return
        vela.change("details", playlist, name.text, about.text, photo)
        close()
    }

    FileDialog {
        id: files
        title: "Pick a photo"
        nameFilters: ["Pictures (*.jpg *.jpeg *.png *.webp)"]
        onAccepted: root.photo = selectedFile.toString()
    }
    Rectangle { anchors.fill: parent; color: "#88000000" }
    MouseArea { anchors.fill: parent; cursorShape: Qt.ArrowCursor; hoverEnabled: true; acceptedButtons: Qt.AllButtons; onWheel: wheel => wheel.accepted = true; onReleased: root.close() }
    Rectangle {
        anchors.centerIn: parent
        width: 385
        height: 42 + 22 + 107 + 20 + 2
        radius: 26
        color: "#f22a2b2e"
        border.width: 1
        border.color: "#1fffffff"
        MouseArea { anchors.fill: parent; cursorShape: Qt.ArrowCursor }
        component Answer: Label {
            id: answer
            signal clicked
            y: 13
            height: 30
            verticalAlignment: Text.AlignVCenter
            font.pixelSize: 15
            font.weight: Font.DemiBold
            Accessible.role: Accessible.Button
            Accessible.name: text
            Accessible.onPressAction: clicked()
            MouseArea { cursorShape: Qt.PointingHandCursor; anchors.fill: parent; anchors.margins: -9; onClicked: answer.clicked() }
        }
        Answer { x: 19; text: "Cancel"; onClicked: root.close() }
        Label { y: 13; width: parent.width; height: 30; horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter; text: "Name & details"; font.pixelSize: 17; font.weight: Font.Bold }
        Answer { x: parent.width - 19 - width; text: "Save"; color: Chosen.accent; opacity: root.canSave ? 1 : 0.45; onClicked: root.save() }

        Item {
            x: 19
            y: 65
            width: 107
            height: 107
            Collage { anchors.fill: parent; corner: 6; visible: root.photo === ""; what: root.what }
            Picture { anchors.fill: parent; corners: Qt.vector4d(6, 6, 6, 6); addresses: root.photo ? [root.photo] : [] }
            Rectangle {
                x: 71
                y: 71
                width: 30
                height: 30
                radius: 15
                color: "#aa000000"
                Icon { name: "camera"; size: 16; ratio: 1.29; anchors.centerIn: parent }
            }
            Accessible.role: Accessible.Button
            Accessible.name: "Pick a photo"
            Accessible.onPressAction: files.open()
            MouseArea { cursorShape: Qt.PointingHandCursor; anchors.fill: parent; onClicked: files.open() }
        }
        component Box: Rectangle { x: 142; width: 224; radius: 6; color: "#1fffffff" }
        Box {
            y: 65
            height: 30
            PageField {
                id: name
                x: 8
                width: parent.width - 16
                height: 30
                font.family: look.text
                font.pixelSize: 17
                color: "#f4f6f7"
                maximumLength: 200
                hint: ""
                Accessible.name: "Name"
                Keys.onReturnPressed: root.save()
                Keys.onEnterPressed: root.save()
                Keys.onTabPressed: about.forceActiveFocus()
            }
        }
        Box {
            y: 111
            height: 61
            Flickable {
                id: view
                x: 8
                y: 6
                width: parent.width - 16
                height: parent.height - 12
                clip: true
                contentHeight: about.height
                boundsBehavior: Flickable.StopAtBounds
                TextEdit {
                    id: about
                    width: view.width
                    height: Math.max(view.height, implicitHeight)
                    wrapMode: TextEdit.Wrap
                    textFormat: TextEdit.PlainText
                    color: "#f4f6f7"
                    selectionColor: Chosen.accent
                    selectByMouse: true
                    font.family: look.text
                    font.pixelSize: 15
                    Accessible.role: Accessible.EditableText
                    Accessible.name: "Description"
                    Keys.onTabPressed: name.forceActiveFocus()
                    onCursorRectangleChanged: {
                        if (cursorRectangle.y < view.contentY) view.contentY = cursorRectangle.y
                        else if (cursorRectangle.y + cursorRectangle.height > view.contentY + view.height) view.contentY = cursorRectangle.y + cursorRectangle.height - view.height
                    }
                }
                Label { visible: about.text === "" && about.preeditText === ""; text: "Add description"; color: "#80f4f6f7"; font.pixelSize: 15 }
            }
        }
    }
}
