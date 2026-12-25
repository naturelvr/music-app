import QtQuick

/// A picture that fills its place, cropped.
ShaderEffect {
    id: root
    /// Best first; the next one is tried when one doesn't exist.
    property list<string> addresses
    property real fadeStart: 1
    property vector4d corners: Qt.vector4d(0, 0, 0, 0)
    /// What stays in view when it is cropped, across and down.
    property vector2d anchor: Qt.vector2d(0.5, 0.5)
    readonly property bool isReady: image.status === Image.Ready

    readonly property vector2d size: Qt.vector2d(width, height)
    readonly property vector2d part: {
        const w = image.implicitWidth, h = image.implicitHeight
        if (w <= 0 || h <= 0) return Qt.vector2d(1, 1)
        const across = width / w, down = height / h, most = Math.max(across, down)
        return Qt.vector2d(across / most, down / most)
    }
    property var source: image
    /// The old picture stays until the new one is there.
    property alias keepsOld: image.retainWhileLoading

    property int place: 0
    onAddressesChanged: place = 0

    visible: (isReady || keepsOld && image.status === Image.Loading) && opacity > 0
    fragmentShader: "../shaders/picture.frag.qsb"

    Image {
        id: image
        visible: false
        asynchronous: true
        source: root.addresses[root.place] ?? ""
        onStatusChanged: if (status === Image.Error && root.place + 1 < root.addresses.length) root.place += 1
    }
}
