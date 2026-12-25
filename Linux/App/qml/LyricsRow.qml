import QtQuick

/// One line of the lyrics with its background voices, or the three dots of a long gap. The word that is sung fills
/// from left to right; the times come from the iPhone app's `LyricsTiming`.
Column {
    id: root
    /// { start, end, lines: [{ small, start, end, words: [[[text, start, end]]] }] }
    required property var row
    required property bool isStill
    required property real size
    /// Seconds; only for the rows that need it.
    required property real time
    /// Stays lit until the next one begins, also when it is over.
    required property bool isHeld
    readonly property real dim: 0.34
    readonly property real edge: 0.18
    readonly property bool isGap: row.lines === undefined

    Repeater {
        model: root.row.lines ?? []
        Flow {
            id: line
            required property var modelData
            readonly property real size: modelData.small ? Math.round(root.size * 0.62) : root.size
            readonly property bool isNow: !root.isStill && root.time >= modelData.start && (root.isHeld || root.time < modelData.end)
            width: root.width
            spacing: space.advanceWidth + 0.22

            TextMetrics { id: space; text: " "; font.family: look.title; font.weight: Font.Bold; font.pixelSize: line.size }
            Repeater {
                model: line.modelData.words
                Row {
                    id: word
                    required property var modelData
                    Repeater {
                        model: word.modelData
                        Label {
                            id: piece
                            required property var modelData
                            readonly property real share: {
                                if (!line.isNow) return 0
                                const from = modelData[1], to = modelData[2]
                                return to > from ? Math.min(1, Math.max(0, (root.time - from) / (to - from))) : root.time >= from ? 1 : 0
                            }
                            readonly property bool isFilling: share > 0 && share < 1
                            text: modelData[0]
                            color: "white"
                            font.family: look.title
                            font.weight: Font.Bold
                            font.pixelSize: line.size
                            spacing: 0.22
                            height: line.size * 1.22
                            verticalAlignment: Text.AlignVCenter
                            opacity: root.isStill ? 0.85 : share > 0 ? 1 : root.dim
                            Behavior on opacity { enabled: !line.isNow; NumberAnimation { duration: 300; easing.type: Easing.OutQuad } }
                            layer.enabled: isFilling
                            layer.effect: ShaderEffect {
                                property real edge: root.edge
                                property real front: -edge + (1 + edge) * piece.share
                                property real dim: root.dim
                                fragmentShader: "../shaders/word.frag.qsb"
                            }
                        }
                    }
                }
            }
        }
    }
    Row {
        visible: root.isGap
        height: root.size * 1.22
        spacing: root.size * 0.28
        readonly property real share: root.isGap ? (root.time - root.row.start) / (root.row.end - root.row.start) : 0
        opacity: share >= 0 && share < 1 ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 300 } }
        Repeater {
            model: 3
            Rectangle {
                required property int index
                anchors.verticalCenter: parent.verticalCenter
                width: root.size * 0.36
                height: width
                radius: width / 2
                opacity: root.dim + (1 - root.dim) * Math.min(1, Math.max(0, parent.share * 3 - index))
            }
        }
    }
}
