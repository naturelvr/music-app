import QtQuick
import VelaWindow
import QtQuick.Effects

/// Settings, over the blurred window.
Item {
    id: root
    property bool isOpen: false
    property string chosen: "Playback"
    readonly property string wanted: field.text.trim().toLowerCase()
    signal leaves
    readonly property var groups: [
        ...Mine.isIn ? [{ name: "Account", pages: [
            { icon: "artist", name: "Account", text: Mine.hasGoogle ? "The Google account Vela is signed in with." : "The account Vela is signed in with.", rows: Mine.name + " " + Mine.email + " Sign out" }] }] : [],
        { name: "Player", pages: [
            { icon: "play", name: "Playback", text: "What plays after your music, and how loud.", rows: "Autoplay Similar songs when your music ends. Even volume Turns loud songs down to match the rest." },
            { icon: "keys", name: "Shortcuts", text: "The keys that work in Vela.", rows: "Play / Pause Space Forward 5 seconds Right Back 5 seconds Left Close a menu or the big player Esc" }] },
        { name: "Interface", pages: [
            { icon: "look", name: "Appearance", text: "How Vela looks.", rows: "Accent colour The Play button, the playing song and switches." }] },
        ...Mine.canChange ? [{ name: "Library", pages: [
            { icon: "incoming", name: "Import music", text: "", rows: "Spotify Apple Music YouTube Music Playlist by link Choose a file Get your file Imported history" }] }] : [],
        { name: "Application", pages: [
            { icon: "storage", name: "Cache & Storage", text: "What Vela keeps on this laptop.", rows: "Covers and lyrics Fetched again when needed." },
            { icon: "info", name: "About", text: "Vela for Linux", rows: "Version" }] }]
    readonly property var found: groups.map(group => ({ name: group.name, pages: group.pages.filter(page => fits(page.name + " " + page.rows)) })).filter(group => group.pages.length > 0)
    readonly property var page: groups.reduce((all, group) => all.concat(group.pages), []).find(page => page.name === chosen)
    function fits(text) { return !wanted || text.toLowerCase().includes(wanted) }
    onWantedChanged: if (wanted && found.length > 0) chosen = found[0].pages[0].name

    visible: opacity > 0
    enabled: isOpen
    opacity: isOpen ? 1 : 0
    Behavior on opacity { enabled: root.isOpen; NumberAnimation { duration: 140; easing.type: Easing.OutQuad } }

    function open(page) {
        chosen = page ?? (Mine.isIn ? "Account" : "Playback")
        field.text = ""
        imports.item?.toStart()
        isOpen = true
        vela.storage(false)
    }
    /// The page that is open already begins again.
    function choose(page) {
        if (chosen === page) imports.item?.toStart()
        chosen = page
    }
    function close() {
        isOpen = false
        field.focus = false
    }

    Rectangle { anchors.fill: parent; color: "#44000000" }
    MouseArea { anchors.fill: parent; cursorShape: Qt.ArrowCursor; hoverEnabled: true; acceptedButtons: Qt.AllButtons; onWheel: wheel => wheel.accepted = true; onReleased: root.close() }
    RectangularShadow { anchors.fill: panel; radius: 20; blur: 28; color: "#88000000" }

    Rectangle {
        id: panel
        x: Math.round((parent.width - width) / 2)
        y: Math.round((parent.height - height) / 2)
        width: 940
        height: Math.min(702, root.height - 16)
        radius: 20
        color: "black"
        MouseArea { anchors.fill: parent; cursorShape: Qt.ArrowCursor }

        // MARK: The list

        Rectangle {
            x: 12
            y: 12
            width: 216
            height: 36
            radius: 10
            color: "#141414"
            PageIcon { x: 13; y: 11.5; name: "findbold"; size: 13 }
            PageField { id: field; x: 35; width: 145; height: 36; size: 13; hint: "Search settings..."; hintColour: "#7d7d7d" }
            PageIcon {
                x: 188
                y: 10.5
                name: "clear"
                size: 15
                visible: field.text !== ""
                colour: "#9a9a9a"
                Accessible.role: Accessible.Button
                Accessible.name: "Clear"
                MouseArea {
                    cursorShape: Qt.PointingHandCursor
                    anchors.fill: parent
                    anchors.margins: -5
                    onClicked: {
                        field.text = ""
                        field.forceActiveFocus()
                    }
                }
            }
        }
        Column {
            x: 10
            y: 46
            width: 220
            Repeater {
                model: root.found
                Column {
                    id: group
                    required property var modelData
                    width: 220
                    PageText { x: 9; height: 40; topPadding: 18; bottomPadding: 6; text: group.modelData.name; size: 13; color: "#828282" }
                    Repeater {
                        model: group.modelData.pages
                        Item {
                            id: place
                            required property var modelData
                            readonly property bool isChosen: root.chosen === modelData.name
                            width: 220
                            height: 33
                            Accessible.role: Accessible.PageTab
                            Accessible.name: modelData.name
                            Accessible.onPressAction: root.choose(modelData.name)
                            Rectangle { width: 220; height: 32; radius: 8; color: place.isChosen ? "#1b1b1b" : hover.hovered ? "#141414" : "transparent" }
                            PageIcon { x: 9; y: 8; name: place.modelData.icon; size: 16; colour: place.isChosen ? "white" : "#9a9a9a" }
                            PageText { x: 36; height: 32; text: place.modelData.name; size: 13; weight: 500; color: place.isChosen ? "white" : "#d0d0d0" }
                            HoverHandler { id: hover }
                            MouseArea { cursorShape: Qt.PointingHandCursor; anchors.fill: parent; onClicked: root.choose(place.modelData.name) }
                        }
                    }
                }
            }
        }

        // MARK: The page

        Rectangle {
            id: side
            x: 240
            y: 8
            width: parent.width - 248
            height: parent.height - 16
            radius: 14
            color: "#1b1b1b"
            /// Pages with pages of their own bring their heading along.
            readonly property var own: imports.item
            readonly property real textAt: own?.canGoBack ? 60 : 20
            Rectangle {
                x: 20
                y: 17
                width: 28
                height: 28
                radius: 8
                color: backHover.hovered ? "#383838" : "#2b2b2b"
                visible: side.own?.canGoBack ?? false
                Accessible.role: Accessible.Button
                Accessible.name: "Back"
                Accessible.onPressAction: side.own.goBack()
                Icon { name: "back"; size: 8; ratio: 0.563; anchors.centerIn: parent }
                HoverHandler { id: backHover }
                MouseArea { cursorShape: Qt.PointingHandCursor; anchors.fill: parent; onClicked: side.own.goBack() }
            }
            PageText { x: side.textAt; y: 19; width: parent.width - x - 60; height: 24; elide: Text.ElideRight; text: side.own?.title ?? root.page?.name ?? ""; size: 18; weight: 600 }
            PageText { x: side.textAt; y: 45; width: parent.width - x - 60; height: 18; elide: Text.ElideRight; text: side.own?.line ?? root.page?.text ?? ""; size: 13; color: "#8a8a8a" }
            Item {
                x: parent.width - 38
                y: 26
                width: 17
                height: 17
                Accessible.role: Accessible.Button
                Accessible.name: "Close"
                Accessible.onPressAction: root.close()
                PageIcon { name: "crossthin"; size: 17; colour: closeHover.hovered ? "white" : "#9a9a9a" }
                HoverHandler { id: closeHover; margin: 8 }
                MouseArea { cursorShape: Qt.PointingHandCursor; anchors.fill: parent; anchors.margins: -8; onClicked: root.close() }
            }
            Loader {
                x: 20
                y: 82
                width: parent.width - 40
                sourceComponent: ({ "Account": account, "Playback": playback, "Shortcuts": shortcuts, "Appearance": appearance, "Cache & Storage": storage, "About": about })[root.chosen] ?? null
            }
            Loader {
                id: imports
                y: 74
                width: parent.width
                height: parent.height - 74
                active: root.chosen === "Import music"
                source: "ImportPages.qml"
            }
        }
    }

    // MARK: The parts

    component Card: Rectangle {
        default property alias rows: column.data
        width: parent ? parent.width : 0
        height: column.height + 8
        radius: 14
        color: "#2b2b2b"
        Column { id: column; x: 16; y: 4; width: parent.width - 32 }
    }
    component Setting: Item {
        id: setting
        property string title
        property string line
        default property alias control: place.data
        width: parent ? parent.width : 0
        height: 58
        visible: root.fits(title + " " + line + " " + root.chosen)
        PageText { y: 10; height: 18; text: setting.title; size: 14; weight: 500 }
        PageText { y: 31; height: 17; text: setting.line; size: 12; color: "#8e8e8e" }
        Item { id: place; x: parent.width - childrenRect.width; y: (58 - childrenRect.height) / 2; width: childrenRect.width; height: childrenRect.height }
    }
    component Switch: Rectangle {
        id: toggle
        property bool isOn: false
        required property string label
        signal pressed
        width: 38
        height: 22
        radius: 11
        color: isOn ? Chosen.accent : "#3d3d3d"
        Behavior on color { ColorAnimation { duration: 150 } }
        Accessible.role: Accessible.CheckBox
        Accessible.name: label
        Accessible.checked: isOn
        Accessible.onPressAction: pressed()
        Rectangle {
            x: toggle.isOn ? 18 : 2
            y: 2
            width: 18
            height: 18
            radius: 9
            color: toggle.isOn ? "#1a1a1a" : "#9c9c9c"
            Behavior on x { NumberAnimation { duration: 150; easing.type: Easing.OutQuad } }
        }
        MouseArea { cursorShape: Qt.PointingHandCursor; anchors.fill: parent; anchors.margins: -6; onClicked: toggle.pressed() }
    }
    component Pill: Rectangle {
        id: pill
        property alias text: words.text
        property bool isButton: false
        signal pressed
        height: 30
        radius: 15
        color: isButton && pillHover.hovered ? "#464646" : "#3a3a3a"
        Accessible.role: isButton ? Accessible.Button : Accessible.StaticText
        Accessible.name: text
        PageText { id: words; width: parent.width; height: 30; horizontalAlignment: Text.AlignHCenter; size: 13; weight: 500; color: pill.isButton ? "white" : "#c4c4c4" }
        readonly property real needed: words.implicitWidth + 24
        HoverHandler { id: pillHover }
        MouseArea { cursorShape: Qt.PointingHandCursor; anchors.fill: parent; enabled: pill.isButton; onClicked: pill.pressed() }
    }

    Component {
        id: account
        Card {
            Item {
                width: parent.width
                height: 60
                Rectangle {
                    y: 10
                    width: 40
                    height: 40
                    radius: 8
                    color: "#3a3a3a"
                    Image { visible: Mine.hasGoogle; width: 18; height: 18; sourceSize: Qt.size(54, 54); source: "qrc:/qt/qml/VelaWindow/App/icons/google.svg"; anchors.centerIn: parent }
                    PageIcon { visible: !Mine.hasGoogle; name: "artist"; size: 19; colour: "#c4c4c4"; anchors.centerIn: parent }
                }
                PageText { x: 52; y: 12; width: parent.width - 152; height: 18; elide: Text.ElideRight; text: Mine.name || Mine.email; size: 14; weight: 500 }
                PageText { x: 52; y: 32; width: parent.width - 152; height: 17; elide: Text.ElideRight; text: Mine.name ? Mine.email : ""; size: 12; color: "#8e8e8e" }
                Pill { x: parent.width - width; y: 15; text: "Sign out"; isButton: true; width: needed; onPressed: root.leaves() }
            }
        }
    }
    Component {
        id: playback
        Card {
            Setting { title: "Autoplay"; line: "Similar songs when your music ends."; Switch { label: "Autoplay"; isOn: Chosen.autoplay; onPressed: vela.set("autoplay", String(!Chosen.autoplay)) } }
            Setting { title: "Even volume"; line: "Turns loud songs down to match the rest."; Switch { label: "Even volume"; isOn: Chosen.evenVolume; onPressed: vela.set("evenVolume", String(!Chosen.evenVolume)) } }
        }
    }
    Component {
        id: shortcuts
        Flow {
            topPadding: 4
            spacing: 8
            Repeater {
                model: [["play", "Play / Pause", "Space"], ["forward", "Forward 5 seconds", "Right"], ["back", "Back 5 seconds", "Left"], ["cross", "Close a menu or the big player", "Esc"]]
                Rectangle {
                    id: chip
                    required property var modelData
                    readonly property real iconSize: modelData[0] === "cross" ? 18 : 22
                    width: key.x + key.width + 7
                    height: 50
                    radius: 12
                    color: "#2b2b2b"
                    PageIcon { id: sign; x: 13; name: chip.modelData[0]; size: chip.iconSize; anchors.verticalCenter: parent.verticalCenter }
                    PageText { id: name; x: 13 + chip.iconSize + 9; height: 50; text: chip.modelData[1]; size: 14; weight: 500 }
                    Rectangle {
                        id: key
                        x: name.x + name.implicitWidth + 17
                        y: 10
                        width: Math.max(30, letters.implicitWidth + 20)
                        height: 30
                        radius: 8
                        color: "#1b1b1b"
                        PageText { id: letters; anchors.centerIn: parent; text: chip.modelData[2]; size: 13; weight: 500 }
                    }
                }
            }
        }
    }
    Component {
        id: appearance
        Card {
            Setting {
                title: "Accent colour"
                line: "The Play button, the playing song and switches."
                Row {
                    spacing: 10
                    Repeater {
                        model: ["#0091ff", "#f4f6f7", "#ff5c5c", "#ffb340", "#4cd27a", "#7f9cff", "#d58cff"]
                        Rectangle {
                            id: dot
                            required property string modelData
                            readonly property bool isChosen: Qt.colorEqual(Chosen.accent, modelData)
                            width: 22
                            height: 22
                            radius: 11
                            color: modelData
                            Accessible.role: Accessible.RadioButton
                            Accessible.name: "Accent colour " + modelData
                            Accessible.checked: isChosen
                            Rectangle { anchors.fill: parent; anchors.margins: -4; radius: 15; color: "transparent"; border.width: 2; border.color: dot.modelData; visible: dot.isChosen }
                            MouseArea { cursorShape: Qt.PointingHandCursor; anchors.fill: parent; anchors.margins: -5; onClicked: vela.set("accent", dot.modelData) }
                        }
                    }
                }
            }
        }
    }
    Component {
        id: storage
        Card {
            Setting {
                title: "Covers and lyrics"
                line: "Fetched again when needed."
                Row {
                    spacing: 10
                    Pill { text: Chosen.storage || "…"; width: Math.max(74, needed) }
                    Pill { text: "Clear"; isButton: true; width: needed; onPressed: vela.storage(true) }
                }
            }
        }
    }
    Component {
        id: about
        Card { Setting { title: "Vela for Linux"; line: "Version " + look.version } }
    }
}
