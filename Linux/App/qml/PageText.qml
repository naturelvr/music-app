import QtQuick

/// Text on the pages, in the search and in the settings.
Text {
    property int size: 15
    property int weight: 400
    color: "white"
    textFormat: Text.PlainText
    font.family: look.page
    font.pixelSize: size
    // The shape for its size comes by itself only on Apple's devices.
    font.variableAxes: look.varies ? ({ wght: weight, opsz: Math.max(17, Math.min(28, size)) }) : ({})
    font.weight: look.varies ? 400 : weight
    font.hintingPreference: Font.PreferNoHinting
    verticalAlignment: Text.AlignVCenter
}
