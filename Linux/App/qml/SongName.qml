import QtQuick

/// The song's name; one that is too long runs past (`NameScroll` in Sources/QueueLogic).
Item {
    id: root
    property string text
    readonly property bool isLong: name.implicitWidth > width + 1
    readonly property real way: name.implicitWidth + 44
    property real shift: 0
    height: 34
    clip: !isLong
    onTextChanged: shift = 0

    Row {
        id: names
        x: -root.shift
        height: parent.height
        spacing: 44
        Label { id: name; text: root.text; font.family: look.title; font.weight: Font.DemiBold; font.pixelSize: 28; height: 34; verticalAlignment: Text.AlignVCenter }
        Label { text: root.text; visible: root.isLong; font: name.font; height: 34; verticalAlignment: Text.AlignVCenter }
    }
    layer.enabled: isLong
    layer.effect: ShaderEffect {
        property real leftEdge: Math.max(0, Math.min(14, root.shift, name.implicitWidth + 14 - root.shift))
        property real rightEdge: 22
        property real across: width
        fragmentShader: "../shaders/edges.frag.qsb"
    }

    SequentialAnimation {
        running: root.isLong && root.visible && root.Window.window.visibility !== Window.Minimized
        loops: Animation.Infinite
        PropertyAction { target: root; property: "shift"; value: 0 }
        PauseAnimation { duration: 2500 }
        NumberAnimation { target: root; property: "shift"; from: 0; to: root.way; duration: root.way / 32 * 1000; easing.type: Easing.InOutQuad }
    }
}
