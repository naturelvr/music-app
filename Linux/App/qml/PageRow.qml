import QtQuick
import VelaWindow

/// A song in a list, or an artist, album or playlist in the search. With a number it is a song of an album.
Rectangle {
    id: root
    property string title
    property string line
    property string length
    property list<string> covers
    property bool isRound: false
    property bool isExplicit: false
    property bool isCurrent: false
    property bool isLiked: false
    /// A star to press.
    property bool canLike: false
    property int number: 0
    readonly property bool isLow: number > 0
    property color under: "#252525"
    /// From the three dots to the right edge.
    property real edge: 0
    /// An × behind the dots.
    property bool canLeave: false
    property bool hasDots: true
    signal clicked
    /// The three dots, or the right button.
    signal asked(Item dots)
    signal dropped
    signal liked

    height: isLow ? 44 : 64
    radius: 6
    color: hover.hovered ? under : "transparent"
    Accessible.role: Accessible.Button
    Accessible.name: title + (line ? ", " + line : "")
    Accessible.onPressAction: clicked()
    HoverHandler { id: hover }
    MouseArea {
        cursorShape: Qt.PointingHandCursor
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        onClicked: mouse => mouse.button === Qt.RightButton ? root.hasDots && root.asked(dots) : root.clicked()
    }

    component Explicit: Rectangle {
        width: 13
        height: 13
        radius: 3
        color: "#3a3a3a"
        PageText { anchors.centerIn: parent; text: "E"; size: 17; scale: 0.5; weight: 600; color: "#c9c9c9" }
    }

    PageText { visible: root.isLow; width: 62; height: parent.height; horizontalAlignment: Text.AlignHCenter; text: root.number; size: 16; color: "#7c7c7c" }
    Picture {
        visible: !root.isLow && isReady
        x: 8
        y: 8
        width: 48
        height: 48
        corners: root.isRound ? Qt.vector4d(24, 24, 24, 24) : Qt.vector4d(6, 6, 6, 6)
        addresses: root.isLow ? [] : root.covers
    }
    Item {
        id: words
        x: 72
        width: (star.visible ? star.x - 2 : time.visible ? time.x - 16 : dots.x - 10) - x
        height: parent.height
        Explicit { id: before; y: 15.5; visible: root.isLow && root.isExplicit }
        PageText {
            x: before.visible ? 20 : 0
            y: root.isLow ? 12 : root.line ? 11 : 22
            width: parent.width - x
            height: 20
            elide: Text.ElideRight
            text: root.title
            size: 16
            color: root.isCurrent ? Chosen.accent : "white"
        }
        Explicit { id: below; y: 36.5; visible: !root.isLow && root.isExplicit && root.line !== "" }
        PageText {
            visible: !root.isLow
            x: below.visible ? 20 : 0
            y: 33
            width: parent.width - x
            height: 20
            elide: Text.ElideRight
            text: root.line
            size: 15
            color: "#a3a3a3"
        }
    }
    PageText {
        id: time
        visible: text !== ""
        x: dots.x - 10 - width
        width: Math.max(34, implicitWidth)
        height: parent.height
        horizontalAlignment: Text.AlignRight
        text: root.length
        size: 15
        font.features: { "tnum": 1 }
        color: "#7c7c7c"
    }
    Item {
        id: star
        visible: root.isLiked || root.canLike
        x: (time.visible ? time.x - 16 + 8 : dots.x) - 32
        y: (parent.height - 32) / 2
        width: 32
        height: 32
        Accessible.role: Accessible.Button
        Accessible.name: root.isLiked ? "Remove from Liked Songs" : "Add to Liked Songs"
        Accessible.onPressAction: root.liked()
        Icon {
            name: root.isLiked ? "starfill" : "star"
            size: 17
            ratio: 1.05
            anchors.centerIn: parent
            visible: root.isLiked || hover.hovered
            colour: starHover.hovered && root.canLike ? "white" : root.isLiked ? "#f4f6f7" : "#8d8d8d"
        }
        HoverHandler { id: starHover }
        MouseArea { cursorShape: Qt.PointingHandCursor; anchors.fill: parent; enabled: root.canLike; onClicked: root.liked() }
    }
    component Small: Item {
        property alias icon: icon.name
        property alias size: icon.size
        property color colour
        signal clicked
        y: (root.height - 32) / 2
        width: 32
        height: 32
        Accessible.role: Accessible.Button
        PageIcon { id: icon; name: ""; size: 16; anchors.centerIn: parent; colour: over.hovered ? "white" : parent.colour }
        HoverHandler { id: over }
        MouseArea { cursorShape: Qt.PointingHandCursor; anchors.fill: parent; onClicked: parent.clicked() }
    }
    Small {
        id: dots
        x: root.width - root.edge - 32 - (root.canLeave ? 40 : 0)
        visible: root.hasDots
        icon: "dots"
        colour: "#8d8d8d"
        Accessible.name: "More"
        onClicked: root.asked(dots)
    }
    Small { x: root.width - root.edge - 32; visible: root.canLeave; icon: "cross"; size: 15; colour: "#9a9a9a"; Accessible.name: "Remove"; onClicked: root.dropped() }
}
