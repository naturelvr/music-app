import QtQuick

/// One of the icons that take turns in the middle button.
Icon {
    id: root
    property bool shows: false
    anchors.centerIn: parent
    scale: shows ? 1 : 0.35
    opacity: shows ? 1 : 0
    Behavior on opacity { NumberAnimation { duration: 130 } }
    Behavior on scale {
        NumberAnimation {
            // `shows` has its new value here already.
            duration: root.shows ? 500 : 130
            easing.type: Easing.BezierSpline
            easing.bezierCurve: root.shows ? [0.3, 1.75, 0.5, 1, 1, 1] : [0.42, 0, 1, 1, 1, 1]
        }
    }
}
