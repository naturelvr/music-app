import QtQuick
import VelaWindow

/// A line to type in.
TextInput {
    id: root
    property alias hint: hint.text
    property alias size: hint.size
    property alias hintColour: hint.color
    signal typed
    verticalAlignment: TextInput.AlignVCenter
    clip: true
    selectByMouse: true
    color: "white"
    selectionColor: Chosen.accent
    font: hint.font
    Accessible.role: Accessible.EditableText
    Accessible.name: hint.text
    HoverHandler { cursorShape: Qt.IBeamCursor }
    cursorDelegate: Rectangle { width: 1.5; color: "white"; visible: root.cursorVisible }
    onTextEdited: typed()
    PageText { id: hint; height: parent.height; visible: root.text === "" && root.preeditText === ""; size: 15; color: "#a8a8a8" }
}
