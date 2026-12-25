import QtQuick

/// The big name of a page. A long one shrinks until it fits, a very long one takes two lines.
PageText {
    id: root
    /// The letters' space at the full size of 48.
    property real tight: -1.55
    /// The middle of a single line, and the end of two.
    required property real middle
    required property real end
    y: lineCount > 1 ? end - implicitHeight : middle - implicitHeight / 2
    wrapMode: Text.Wrap
    maximumLineCount: 2
    elide: Text.ElideRight
    lineHeightMode: Text.FixedHeight
    lineHeight: size * 7 / 6
    size: Math.max(36, Math.min(48, Math.floor(47.5 * width / Math.max(1, full.implicitWidth))))
    weight: 700
    font.letterSpacing: tight * size / 48
    PageText { id: full; visible: false; text: root.text; size: 48; weight: 700; font.letterSpacing: root.tight }
}
