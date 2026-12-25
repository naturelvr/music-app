import QtQuick

Image {
    required property string name
    required property real size
    /// Width by height.
    required property real ratio
    width: size
    height: size / ratio
    source: look.icons + name + ".svg"
    sourceSize: Qt.size(Math.round(width * Screen.devicePixelRatio * 2), Math.round(height * Screen.devicePixelRatio * 2))
    smooth: true
    mipmap: true
}
