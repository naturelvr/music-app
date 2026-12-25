import QtQuick

Window {
    id: window
    width: 1120
    height: 800
    // The trial has the drawn size only.
    minimumWidth: width
    maximumWidth: width
    minimumHeight: height
    maximumHeight: height
    visible: true
    title: "Vela"
    color: "transparent"
    flags: Qt.Window | Qt.FramelessWindowHint

    SearchPage { id: search; Component.onCompleted: start() }
    Player {
        id: player
        x: 718
        TapHandler { onTapped: search.endTyping() }
    }

    Shortcut {
        sequence: "Space"
        enabled: !search.isTyping
        onActivated: player.toggle()
    }
}
