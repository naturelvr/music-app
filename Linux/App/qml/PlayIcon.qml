import QtQuick
import VelaWindow
import QtQuick.Shapes

/// The triangle turns into the two bars: two four-sided halves that move, with round corners.
Shape {
    id: root
    property real size: 18
    property bool isPlaying: Now.isPlaying
    property color colour: "white"
    property real k: isPlaying ? 1 : 0
    Behavior on k {
        NumberAnimation { duration: 170; easing.type: Easing.BezierSpline; easing.bezierCurve: [1 / 3, 0, 2 / 3, 1, 1, 1] }
    }
    readonly property var triangle: [[[-3.7, -5], [1.15, -2.5], [1.15, 2.5], [-3.7, 5]], [[1.15, -2.5], [6, 0], [6, 0], [1.15, 2.5]]]
    readonly property var bars: [[[-5.1, -5.1], [-3, -5.1], [-3, 5.1], [-5.1, 5.1]], [[3, -5.1], [5.1, -5.1], [5.1, 5.1], [3, 5.1]]]
    function half(i, k) {
        const at = j => Qt.point(...[0, 1].map(c => (9 + triangle[i][j][c] + (bars[i][j][c] - triangle[i][j][c]) * k) * size / 18))
        return [at(0), at(1), at(2), at(3), at(0)]
    }

    width: size
    height: size
    preferredRendererType: Shape.CurveRenderer
    component Half: ShapePath {
        property alias path: line.path
        strokeWidth: (3.7 - 0.3 * root.k) * root.size / 18
        strokeColor: root.colour
        fillColor: root.colour
        joinStyle: ShapePath.RoundJoin
        capStyle: ShapePath.RoundCap
        startX: line.path[0].x
        startY: line.path[0].y
        PathPolyline { id: line }
    }
    Half { path: root.half(0, root.k) }
    Half { path: root.half(1, root.k) }
}
