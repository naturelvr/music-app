import QtQuick

/// Vela's ribbon, the four places and the account, as icons on the frame.
Item {
    id: root
    property string page
    signal chosen(string page)
    width: 68

    // As wide as the places below it. Its upper and lower edges lie on whole pixels.
    ShaderEffect {
        x: 8.585
        y: 2.582
        width: 50.83
        height: width
        readonly property real pixel: 1 / (width * Screen.devicePixelRatio)
        readonly property var source: Image { sourceSize: Qt.size(816, 816); source: "qrc:/qt/qml/VelaWindow/App/icons/logo.svg" }
        fragmentShader: "../shaders/logo.frag.qsb"
    }
    Column {
        x: 12
        y: 60
        spacing: 8
        Repeater {
            model: [
                { page: "home", text: "Home", size: 20, ratio: 1.136 }, { page: "search", text: "Search", size: 18, ratio: 1 },
                { page: "library", text: "Library", size: 18.5, ratio: 0.985 }, { page: "settings", text: "Settings", size: 19, ratio: 1 }
            ]
            Rectangle {
                id: place
                required property var modelData
                readonly property bool isChosen: root.page === modelData.page
                width: 44
                height: 36
                radius: 10
                color: isChosen ? "#1affffff" : hover.hovered ? "#12ffffff" : "transparent"
                Accessible.role: Accessible.PageTab
                Accessible.name: modelData.text
                Accessible.onPressAction: root.chosen(modelData.page)
                Icon {
                    name: place.modelData.page === "settings" ? "gear" : place.modelData.page
                    size: place.modelData.size
                    ratio: place.modelData.ratio
                    anchors.centerIn: parent
                    colour: place.isChosen || hover.hovered ? "#f4f6f7" : "#99f4f6f7"
                }
                HoverHandler { id: hover; cursorShape: Qt.PointingHandCursor }
                TapHandler { gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: root.chosen(place.modelData.page) }
                Tip { x: 60; text: place.modelData.text; isShown: hover.hovered }
            }
        }
    }
    Rectangle {
        x: 14
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 12
        width: 40
        height: 40
        radius: 8
        color: accountHover.hovered ? "#38393d" : "#2a2b2e"
        Face { anchors.fill: parent; radius: 8; color: "transparent"; letterSize: 15 }
        Accessible.role: Accessible.PageTab
        Accessible.name: "Account"
        Accessible.onPressAction: root.chosen("account")
        Rectangle { anchors.fill: parent; anchors.margins: -1.5; radius: 9.5; color: "transparent"; border.width: 1.5; border.color: "#f4f6f7"; visible: root.page === "account" }
        HoverHandler { id: accountHover; cursorShape: Qt.PointingHandCursor }
        TapHandler { gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: root.chosen("account") }
        Tip { x: 58; text: "Account"; isShown: accountHover.hovered }
    }

    component Tip: Rectangle {
        property alias text: name.text
        property bool isShown
        visible: isShown
        anchors.verticalCenter: parent.verticalCenter
        width: name.implicitWidth + 24
        height: 32
        radius: 9
        color: "#2a2b2e"
        border.width: 1
        border.color: "#24ffffff"
        Label { id: name; x: 12; height: 32; verticalAlignment: Text.AlignVCenter; font.pixelSize: 14 }
    }
}
