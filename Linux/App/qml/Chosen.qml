pragma Singleton
import QtQuick

/// What was chosen in Settings.
Item {
    id: root
    property color accent: "#0091ff"
    property bool autoplay: true
    property bool evenVolume: true
    property bool libraryIsGrid: true
    property bool libraryByTitle: false
    /// "84 MB"; empty until it was asked for.
    property string storage: ""

    Connections {
        target: vela
        function onMessage(m) {
            if (m.type === "settings") {
                root.accent = m.accent
                root.autoplay = m.autoplay
                root.evenVolume = m.evenVolume
                root.libraryIsGrid = m.libraryIsGrid
                root.libraryByTitle = m.libraryByTitle
            } else if (m.type === "storage") {
                root.storage = m.size
            }
        }
    }
}
