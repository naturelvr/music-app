import QtQuick

/// One line of the lyrics with its background voices, or the three dots of a long gap. The word that is sung fills from
/// left to right, and its letters rise, grow and glow one after another, as on the iPhone (`LyricsPanel`,
/// `LyricsValues`). A line that is over stays lit until the next one begins, then it fades. The times come from the iPhone app's `LyricsTiming`.
Column {
    id: root
    /// { start, end, lines: [{ small, start, end, words: [[[text, start, end, letters]]] }] }
    required property var row
    required property bool isStill
    /// The song jumped: colours change at once.
    property bool isJump: false
    /// When the next row begins.
    property real until: 0
    /// Only the lines have times.
    required property bool isByLine
    required property real size
    /// Seconds.
    required property real time
    readonly property real dim: 0.34
    readonly property real edge: 0.18
    readonly property real rise: 0.12
    readonly property real settle: 0.45
    readonly property bool isGap: row.lines === undefined

    Repeater {
        model: root.row.lines ?? []
        Flow {
            id: line
            required property var modelData
            readonly property real size: modelData.small ? Math.round(root.size * 0.62) : root.size
            /// Not yet, sung, letters still settling, over.
            readonly property int phase: root.time < modelData.start ? 0 : root.time < modelData.end ? 1
                                         : !root.isByLine && root.time < modelData.end + root.settle + 0.1 ? 2 : 3
            width: root.width
            spacing: space.advanceWidth + 0.22
            opacity: root.isStill ? 0.85 : phase > 1 && root.time >= root.until ? root.dim : 1
            Behavior on opacity { enabled: !root.isJump; NumberAnimation { duration: 300; easing.type: Easing.OutQuad } }

            TextMetrics { id: space; text: " "; font.family: look.title; font.weight: Font.Bold; font.pixelSize: line.size }
            Repeater {
                model: line.modelData.words
                Row {
                    id: word
                    required property var modelData
                    Repeater {
                        model: word.modelData
                        Item {
                            id: piece
                            required property var modelData
                            readonly property real from: modelData[1]
                            readonly property real to: modelData[2]
                            readonly property bool isMoving: !root.isStill && !root.isByLine && (line.phase === 1 || line.phase === 2)
                                                             && root.time >= from - root.rise && root.time < to + root.settle
                            width: whole.implicitWidth
                            height: line.size * 1.22

                            Label {
                                id: whole
                                height: parent.height
                                verticalAlignment: Text.AlignVCenter
                                visible: !piece.isMoving
                                text: piece.modelData[0]
                                color: "white"
                                font.family: look.title
                                font.weight: Font.Bold
                                font.pixelSize: line.size
                                spacing: 0.22
                                opacity: root.isStill || line.phase === 3 || line.phase > 0 && (root.isByLine || root.time >= piece.to) ? 1 : root.dim
                                Behavior on opacity { enabled: root.isByLine && !root.isJump; NumberAnimation { duration: 300; easing.type: Easing.OutQuad } }
                            }
                            Loader {
                                active: piece.isMoving
                                readonly property real pad: Math.ceil(line.size * 0.4)
                                x: -pad
                                y: -pad
                                width: piece.width + 2 * pad
                                height: piece.height + 2 * pad
                                sourceComponent: Item {
                                    id: wave
                                    readonly property real pad: parent.pad
                                    readonly property var letters: piece.modelData[3]
                                    layer.enabled: true
                                    layer.effect: ShaderEffect {
                                        property real edge: root.edge
                                        property real front: -edge + (1 + edge) * (piece.to > piece.from ? Math.min(1, Math.max(0, (root.time - piece.from) / (piece.to - piece.from))) : root.time >= piece.from ? 1 : 0)
                                        property real dim: root.dim
                                        property real pad: wave.pad
                                        property real glow: line.size * 3 / 26
                                        property vector2d size: Qt.vector2d(width, height)
                                        fragmentShader: "../shaders/word.frag.qsb"
                                    }
                                    FontMetrics { id: metrics; font: whole.font }
                                    Repeater {
                                        model: wave.letters
                                        Label {
                                            id: letter
                                            required property int index
                                            required property string modelData
                                            /// 0...1 (`LyricsTiming.letterLift`).
                                            readonly property real lift: {
                                                const middle = piece.from + (piece.to - piece.from) * (index + 0.5) / wave.letters.length
                                                const past = root.time - middle
                                                const x = Math.min(1, Math.max(0, past < 0 ? 1 + past / root.rise : 1 - past / root.settle))
                                                return x * x * (3 - 2 * x)
                                            }
                                            // Where it stands in the whole word, so nothing jumps.
                                            x: wave.pad + metrics.advanceWidth(wave.letters.slice(0, index).join(""))
                                            y: wave.pad - line.size * 3 / 26 * lift
                                            height: piece.height
                                            verticalAlignment: Text.AlignVCenter
                                            text: modelData
                                            color: Qt.rgba(1, lift, 0, 1)
                                            font: whole.font
                                            transform: Scale { origin.x: letter.width / 2; origin.y: letter.height * 0.8; xScale: 1 + 0.08 * letter.lift; yScale: xScale }
                                        }
                                    }
                                }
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
        Behavior on opacity { enabled: !root.isJump; NumberAnimation { duration: 300; easing.type: Easing.OutQuad } }
        // They breathe: 12 % bigger and back in 1.6 s.
        transform: Scale { origin.y: root.size * 0.61; xScale: root.isGap ? 1 + 0.06 * (1 - Math.cos(2 * Math.PI * root.time / 1.6)) : 1; yScale: xScale }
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
