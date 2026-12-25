import QtQuick
import VelaWindow

/// A button on a page: an icon, words, or both.
Rectangle {
    id: root
    property string icon
    property real size: 19
    property string text
    property real gap: 11
    /// Play.
    property bool isMain: false
    /// In the accent colour.
    property bool isOn: false
    readonly property real words: name.implicitWidth
    required property string label
    signal clicked

    width: 52
    height: 32
    radius: 8
    opacity: enabled ? 1 : 0.4
    color: isMain ? hover.hovered ? Qt.darker(Chosen.accent, 1.064) : Chosen.accent : hover.hovered ? "#2effffff" : "#1cffffff"
    Behavior on color { ColorAnimation { duration: 120 } }
    Accessible.role: Accessible.Button
    Accessible.name: label
    Accessible.onPressAction: clicked()

    Row {
        anchors.centerIn: parent
        spacing: root.gap
        PageIcon { name: root.icon; size: root.size; colour: root.isMain ? "#161616" : root.isOn ? Chosen.accent : "#f2f2f2"; visible: root.icon !== ""; anchors.verticalCenter: parent.verticalCenter }
        PageText { id: name; visible: root.text !== ""; text: root.text; size: 15; color: root.isMain ? "#161616" : "#f2f2f2"; anchors.verticalCenter: parent.verticalCenter }
    }
    HoverHandler { id: hover }
    MouseArea { cursorShape: Qt.PointingHandCursor; anchors.fill: parent; onClicked: root.clicked() }
}
