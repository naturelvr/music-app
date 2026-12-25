import QtQuick
import VelaWindow

/// A small button: an icon on a square with round corners that shows under the pointer.
Rectangle {
    id: root
    property alias icon: icon.name
    property alias size: icon.size
    property alias ratio: icon.ratio
    required property string label
    property color colour: "#b3f4f6f7"
    property color hoverColour: "#f4f6f7"
    property color hoverBack: "#14ffffff"
    /// Filled with the highlight.
    property bool isLit: false
    property alias turn: icon.rotation
    readonly property bool isHovered: hover.hovered
    signal clicked

    width: 32
    height: 32
    radius: 9
    color: isLit ? Now.highlight : hover.hovered ? hoverBack : "transparent"
    Accessible.role: Accessible.Button
    Accessible.name: label
    Accessible.onPressAction: clicked()

    Icon {
        id: icon
        name: ""
        size: 17
        ratio: 1
        // On whole points, so the icon stays sharp.
        x: Math.round((root.width - width) / 2)
        y: Math.round((root.height - height) / 2)
        colour: root.isLit ? Now.ink : hover.hovered ? root.hoverColour : root.colour
    }
    HoverHandler { id: hover; cursorShape: Qt.PointingHandCursor }
    TapHandler { gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: root.clicked() }
}
