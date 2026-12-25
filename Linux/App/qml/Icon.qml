import QtQuick

/// One of the icons, in one colour.
ShaderEffect {
    id: root
    required property string name
    required property real size
    /// Width by height.
    required property real ratio
    property string folder: look.icons
    property color colour: "#f4f6f7"
    property var source: Image {
        source: root.name ? root.folder + root.name + ".svg" : ""
        sourceSize: Qt.size(Math.round(root.width * Screen.devicePixelRatio * 2), Math.round(root.height * Screen.devicePixelRatio * 2))
        mipmap: true
        smooth: true
    }
    width: size
    height: size / ratio
    fragmentShader: "../shaders/tint.frag.qsb"
}
