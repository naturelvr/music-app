import QtQuick

/// Minimise or close, over the cover.
Rectangle {
    id: root
    property alias icon: icon.name
    property alias ratio: icon.ratio
    required property string label
    signal clicked

    width: 28
    height: 28
    radius: 14
    color: hover.hovered ? "#80000000" : "#4d000000"
    Accessible.role: Accessible.Button
    Accessible.name: label
    Accessible.onPressAction: clicked()

    Icon { id: icon; name: ""; ratio: 1; size: 10; opacity: 0.85; anchors.centerIn: parent }
    HoverHandler { id: hover }
    TapHandler { gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: root.clicked() }
}
