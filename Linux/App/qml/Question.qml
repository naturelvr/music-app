import QtQuick
import VelaWindow

/// Asks before something that can't be taken back by a press.
Item {
    id: root
    property string title
    property string text
    property string yes
    property string no: "Cancel"
    property var run: null
    readonly property bool isOpen: visible
    visible: false
    function ask(title, text, yes, run, no) {
        root.title = title
        root.text = text
        root.yes = yes
        root.run = run
        root.no = no ?? "Cancel"
        visible = true
    }
    function close() { visible = false }

    Rectangle { anchors.fill: parent; color: "#88000000" }
    MouseArea { anchors.fill: parent; cursorShape: Qt.ArrowCursor; hoverEnabled: true; acceptedButtons: Qt.AllButtons; onWheel: wheel => wheel.accepted = true; onReleased: root.close() }
    Rectangle {
        anchors.centerIn: parent
        width: 300
        height: column.height + 22 + 16
        radius: 26
        color: "#f22a2b2e"
        border.width: 1
        border.color: "#1fffffff"
        MouseArea { anchors.fill: parent; cursorShape: Qt.ArrowCursor }
        Column {
            id: column
            x: 16
            y: 22
            width: 268
            Label { width: parent.width; height: 22; horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter; text: root.title; font.pixelSize: 17; font.weight: Font.DemiBold }
            Item { width: 1; height: 6 }
            Label { x: 6; width: parent.width - 12; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.Wrap; lineHeightMode: Text.FixedHeight; lineHeight: 19; text: root.text; color: "#b3f4f6f7"; font.pixelSize: 14 }
            Item { width: 1; height: 18 }
            Row {
                spacing: 8
                component Answer: Rectangle {
                    id: answer
                    property alias text: words.text
                    property alias ink: words.color
                    signal clicked
                    width: 130
                    height: 44
                    radius: 22
                    color: over.hovered ? "#2effffff" : "#1cffffff"
                    Accessible.role: Accessible.Button
                    Accessible.name: text
                    Accessible.onPressAction: clicked()
                    Label { id: words; anchors.centerIn: parent; font.pixelSize: 16; font.weight: Font.DemiBold }
                    HoverHandler { id: over }
                    MouseArea { cursorShape: Qt.PointingHandCursor; anchors.fill: parent; onClicked: answer.clicked() }
                }
                Answer { text: root.no; onClicked: root.close() }
                Answer {
                    text: root.yes
                    ink: "#ff453a"
                    onClicked: {
                        root.close()
                        root.run()
                    }
                }
            }
        }
    }
}
