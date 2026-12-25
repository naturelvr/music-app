import QtQuick

Text {
    /// Apple's letter spacing for this size (Human Interface Guidelines, Typography).
    property real spacing: ({ 12: 0, 13: -0.08, 14: -0.15, 15: -0.23, 16: -0.31, 17: -0.43, 26: 0.3, 28: 0.38, 30: 0.4 })[font.pixelSize] ?? 0
    color: "#f4f6f7"
    textFormat: Text.PlainText
    font.family: look.text
    font.letterSpacing: spacing
    font.hintingPreference: Font.PreferNoHinting
}
