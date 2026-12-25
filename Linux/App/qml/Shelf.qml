import QtQuick
import VelaWindow

/// A row of albums or singles, dragged sideways.
Item {
    id: root
    property string title
    /// Grows at its end; what is there stays where it is.
    property var items: []
    onItemsChanged: {
        if (rows.count > items.length) rows.clear()
        while (rows.count < items.length) rows.append({ at: rows.count })
    }
    ListModel { id: rows }
    /// Dragged towards its end.
    signal neared
    height: 42 + 28 + 19 + 277

    PageText { x: 24; y: 42; height: 28; text: root.title; size: 22; weight: 500 }
    ListView {
        id: list
        x: 24
        y: 89
        width: parent.width - 48
        height: 277
        orientation: ListView.Horizontal
        spacing: 16
        boundsBehavior: Flickable.StopAtBounds
        Scroll { view: list; isSideways: true }
        cacheBuffer: 400
        model: rows
        currentIndex: -1
        onContentXChanged: if (contentX > 0 && contentX + width * 2 > contentWidth) root.neared()
        layer.enabled: true
        layer.effect: ShaderEffect {
            property real leftEdge: 0
            property real rightEdge: Math.max(0, Math.min(34, list.contentWidth - list.width - list.contentX))
            property real across: width
            fragmentShader: "../shaders/edges.frag.qsb"
        }
        delegate: Item {
            id: item
            required property int at
            readonly property var modelData: root.items[at]
            width: 180
            height: 230
            Accessible.role: Accessible.Button
            Accessible.name: modelData.title + ", " + modelData.line
            Accessible.onPressAction: open()
            function open() { Pop.went("album", modelData.id, { title: modelData.title, covers: modelData.covers }) }
            Picture { width: 180; height: 180; corners: Qt.vector4d(6, 6, 6, 6); addresses: item.modelData.covers }
            PageText { y: 190; width: 180; height: 18; elide: Text.ElideRight; text: item.modelData.title; size: 14; weight: 500 }
            PageText { y: 210; width: 180; height: 18; elide: Text.ElideRight; text: item.modelData.line; size: 13; color: "#7f7f7f" }
            MouseArea { cursorShape: Qt.PointingHandCursor; anchors.fill: parent; onClicked: item.open() }
        }
        HoverHandler { cursorShape: list.contentWidth <= list.width ? Qt.ArrowCursor : list.dragging ? Qt.ClosedHandCursor : Qt.OpenHandCursor }
    }
}
