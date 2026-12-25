import QtQuick

/// Stands where a page comes that isn't built yet.
Item {
    id: root
    property string page
    readonly property var names: ({ home: "Home", library: "Your Library", account: "Account" })
    Label { x: 24; y: 20; height: 36; verticalAlignment: Text.AlignVCenter; text: root.names[root.page] ?? ""; font.family: look.title; font.weight: Font.Bold; font.pixelSize: 30 }
    Label { x: 24; y: 68; text: "Comes with your account."; color: "#99f4f6f7"; font.pixelSize: 15 }
}
