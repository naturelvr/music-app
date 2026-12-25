pragma Singleton
import QtQuick

/// What was chosen in Settings.
Item {
    id: root
    property color accent: "#0091ff"
    property bool autoplay: true
    property bool evenVolume: true
    /// "84 MB"; empty until it was asked for.
    property string storage: ""

    Connections {
        target: vela
        function onMessage(m) {
            if (m.type === "settings") {
                root.accent = m.accent
                root.autoplay = m.autoplay
                root.evenVolume = m.evenVolume
            } else if (m.type === "storage") {
                root.storage = m.size
            }
        }
    }
}
