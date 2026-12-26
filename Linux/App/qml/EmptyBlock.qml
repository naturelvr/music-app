import QtQuick
import VelaWindow

/// A page with nothing on it yet: what comes here, and a button for it.
Column {
    id: root
    property alias title: title.text
    property alias text: text.text
    property alias button: button.text
    signal clicked
    x: Math.round((parent.width - 420) / 2)
    width: 420
    Label { id: title; width: 420; height: 28; horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter; font.family: look.title; font.weight: Font.DemiBold; font.pixelSize: 20 }
    Item { width: 1; height: 6 }
    Label { id: text; width: 420; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.Wrap; lineHeightMode: Text.FixedHeight; lineHeight: 20; font.pixelSize: 15; color: "#99f4f6f7" }
    Item { width: 1; height: 18; visible: button.visible }
    PageButton { id: button; anchors.horizontalCenter: parent.horizontalCenter; visible: root.button !== ""; isMain: true; label: text; width: words + 28; onClicked: root.clicked() }
}
