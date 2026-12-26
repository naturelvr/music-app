import QtQuick
import QtQuick.Dialogs
import VelaWindow

/// The first start of a new account, over the whole window: the name, the music, a few artists. An empty Home opens the artists alone.
Item {
    id: root
    property real corner: 12
    /// Only the artists, from Home.
    property bool isAlone: false
    readonly property bool isOpen: Mine.cover === "first" || isAlone
    /// name, music, artists
    property string page: "name"
    /// Google gave the name: then "music" is the first page.
    property bool hadName: false
    /// A photo that was picked just now.
    property string photo: ""
    readonly property bool canGoBack: page === "artists" || page === "music" && !hadName
    readonly property int picked: Mine.items.filter(item => item.kind === "artist").length

    visible: opacity > 0
    enabled: isOpen
    opacity: isOpen ? 1 : 0
    Behavior on opacity { NumberAnimation { duration: 250; easing.type: Easing.OutQuad } }

    function openArtists() {
        words.text = ""
        page = "artists"
        vela.account("artists")
        words.forceActiveFocus()
    }
    function openAlone() {
        isAlone = true
        openArtists()
    }
    /// The words go first, then the page.
    function stepBack() {
        if (page === "artists" && words.text) words.text = ""
        else goBack()
    }
    function goBack() {
        if (!canGoBack) return
        words.focus = false
        if (isAlone) return isAlone = false
        page = page === "artists" ? "music" : "name"
        if (page === "name") name.forceActiveFocus()
    }
    function saveName() {
        if (!canSave) return
        vela.account("profile", name.text, photo)
        photo = ""
        toMusic()
    }
    function toMusic() {
        name.focus = false
        page = "music"
    }
    readonly property bool canSave: name.text.trim() !== "" || photo !== "" || Mine.photo.length > 0

    Connections {
        target: Mine
        function onCoverChanged() {
            // Someone else, or nobody.
            if (Mine.cover !== "none") root.isAlone = false
            if (Mine.cover !== "first") return
            root.hadName = Mine.name !== ""
            root.page = root.hadName ? "music" : "name"
            root.photo = ""
            name.text = ""
            if (!root.hadName) Qt.callLater(() => name.forceActiveFocus())
        }
    }

    DoorTop { corner: root.corner; canGoBack: root.canGoBack; onWentBack: root.goBack() }

    component Title: SignIn.Title { leftPadding: 0; horizontalAlignment: Text.AlignHCenter; font.pixelSize: 28; font.letterSpacing: 0.38 }
    component Line: SignIn.Line { leftPadding: 0; horizontalAlignment: Text.AlignHCenter }
    component Gap: Item { width: 370 }

    // MARK: The name

    FileDialog {
        id: files
        title: "Pick a photo"
        nameFilters: ["Pictures (*.jpg *.jpeg *.png *.webp)"]
        onAccepted: root.photo = selectedFile.toString()
    }
    Column {
        visible: root.page === "name"
        x: (parent.width - 370) / 2
        y: 150
        width: 370
        Title { text: "What’s your name?" }
        Gap { height: 30 }
        Rectangle {
            x: 131
            width: 108
            height: 108
            radius: 54
            color: faceHover.hovered ? "#2effffff" : "#1fffffff"
            border.width: 1
            border.color: "#2effffff"
            Accessible.role: Accessible.Button
            Accessible.name: "Pick a photo"
            Accessible.onPressAction: files.open()
            readonly property string letter: [...name.text.trim()][0]?.toUpperCase() ?? ""
            Label { anchors.centerIn: parent; visible: !face.isReady; text: parent.letter; font.family: look.title; font.weight: Font.DemiBold; font.pixelSize: 44 }
            PageIcon { anchors.centerIn: parent; visible: !face.isReady && parent.letter === ""; name: "artist"; size: 44 }
            Picture { id: face; anchors.fill: parent; corners: Qt.vector4d(54, 54, 54, 54); addresses: root.photo ? [root.photo] : Mine.photo }
            Rectangle {
                x: 74
                y: 74
                width: 34
                height: 34
                radius: 17
                color: "#2f3034"
                Icon { name: "camera"; size: 18; ratio: 1.29; anchors.centerIn: parent }
            }
            HoverHandler { id: faceHover }
            MouseArea { cursorShape: Qt.PointingHandCursor; anchors.fill: parent; onClicked: files.open() }
        }
        Gap { height: 26 }
        TextInput {
            id: name
            width: 370
            height: 52
            horizontalAlignment: TextInput.AlignHCenter
            verticalAlignment: TextInput.AlignVCenter
            clip: true
            selectByMouse: true
            maximumLength: 30
            color: "#f4f6f7"
            selectionColor: Chosen.accent
            font.family: look.title
            font.weight: Font.DemiBold
            font.pixelSize: 24
            font.hintingPreference: Font.PreferNoHinting
            Accessible.role: Accessible.EditableText
            Accessible.name: "Your name"
            cursorDelegate: Rectangle { width: 2; color: Chosen.accent; visible: name.cursorVisible }
            HoverHandler { cursorShape: Qt.IBeamCursor }
            onAccepted: root.saveName()
            Label { anchors.fill: parent; horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter; visible: name.text === "" && name.preeditText === ""; text: "Your name"; font: name.font; color: "#66f4f6f7" }
        }
        Rectangle { width: 370; height: 1; color: "#73ffffff" }
        Line { topPadding: 8; font.pixelSize: 13; lineHeight: 18; color: "#80f4f6f7"; text: "It’s shown on your playlists. You can change\nyour name and photo later in Settings." }
        Gap { height: 44 }
        SignIn.Wide { text: "Continue"; enabled: root.canSave; onClicked: root.saveName() }
        Gap { height: 18 }
        SignIn.Link { text: "Skip"; onClicked: root.toMusic() }
    }

    // MARK: The music

    component Card: Rectangle {
        id: card
        property alias icon: icon.name
        property alias title: title.text
        property alias line: line.text
        signal clicked
        width: 370
        height: 76
        radius: 20
        color: cardHover.hovered ? "#1cffffff" : "#12ffffff"
        border.width: 1
        border.color: "#1affffff"
        Accessible.role: Accessible.Button
        Accessible.name: title.text + ", " + line.text
        Accessible.onPressAction: clicked()
        PageIcon { id: icon; name: ""; x: 18; size: 22; anchors.verticalCenter: parent.verticalCenter }
        Label { id: title; x: 56; y: 18; height: 20; verticalAlignment: Text.AlignVCenter; font.pixelSize: 16; font.weight: Font.DemiBold }
        Label { id: line; x: 56; y: 38; height: 20; verticalAlignment: Text.AlignVCenter; font.pixelSize: 14; color: "#99f4f6f7" }
        Icon { name: "forward"; size: 8; ratio: 0.563; x: parent.width - 26; anchors.verticalCenter: parent.verticalCenter; colour: "#9ef4f6f7" }
        HoverHandler { id: cardHover }
        MouseArea { cursorShape: Qt.PointingHandCursor; anchors.fill: parent; onClicked: card.clicked() }
    }
    // Open a backup stands here too as soon as it is built (LINUX.md, part 3).
    /// How the import goes on; "": nothing is being imported.
    property string importing: ""
    Connections { target: vela; function onMessage(m) { if (m.type === "import") root.importing = m.status } }
    readonly property bool hasMusic: importing !== "" || Mine.lists.length > 0 || Mine.likeCount > 0
    Column {
        visible: root.page === "music"
        x: (parent.width - 370) / 2
        y: 168
        width: 370
        Title { text: "Bring your music" }
        Gap { height: 8 }
        Line { text: "You can also do this later." }
        Gap { height: 30 }
        Card { icon: "incoming"; title: "Import music"; line: root.importing || (root.hasMusic ? "Added to your Library" : "Spotify, Apple Music, YouTube Music"); onClicked: Pop.importAsked() }
        Gap { height: 12 }
        Card {
            icon: "artist"
            title: "Pick a few artists"
            line: root.picked === 0 ? "Home starts with their mixes" : root.picked === 1 ? "1 artist picked" : root.picked + " artists picked"
            onClicked: root.openArtists()
        }
        Gap { height: 50 }
        SignIn.Wide { text: isGrey ? "Start with an empty library" : "Done"; isGrey: !root.picked && !root.hasMusic; onClicked: vela.account("started") }
    }

    // MARK: The artists

    property string status: "loading"
    property int count: 0
    property bool canGoOn: false
    property var artists: []
    property string foundProblem: ""
    readonly property bool isSearching: words.text.trim() !== ""
    /// What the grid shows.
    ListModel { id: faces }
    /// New ones among those that stand there grow in; a whole other list is just there.
    function fill(items, isOther) {
        grid.isStill = isOther || faces.count === 0
        if (isOther) faces.clear()
        for (let i = 0; i < items.length; i++) {
            const item = items[i], now = { key: item.id, name: item.name, covers: item.covers.join("\n"), isPicked: item.isPicked }
            if (i < faces.count && faces.get(i).key === item.id) faces.setProperty(i, "isPicked", item.isPicked)
            else faces.insert(i, now)
        }
        if (faces.count > items.length) faces.remove(items.length, faces.count - items.length)
    }
    Connections {
        target: vela
        function onMessage(m) {
            if (m.type === "artists") {
                root.status = m.status
                root.count = m.count
                root.canGoOn = m.canGoOn
                root.artists = m.items
                if (!root.isSearching) return root.fill(m.items, m.items[0]?.id !== (faces.count ? faces.get(0).key : ""))
                const picked = m.items.filter(item => item.isPicked).map(item => item.id)
                for (let i = 0; i < faces.count; i++) faces.setProperty(i, "isPicked", picked.includes(faces.get(i).key))
            } else if (m.type === "foundArtists" && root.isSearching) {
                root.foundProblem = m.problem
                root.fill(m.items, true)
                grid.contentY = grid.originY - grid.topMargin
            }
        }
    }
    function press(id, isPicked) {
        vela.account("pickArtist", id)
        // Back to the page, where it stands first now.
        if (isSearching && !isPicked) words.text = ""
    }

    Item {
        anchors.fill: parent
        visible: root.page === "artists"
        Title { y: 44; text: "Pick a few artists" }
        Line { y: 86; text: "Popular right now. Click one to see similar ones." }
        Rectangle {
            x: (parent.width - 370) / 2
            y: 124
            width: 370
            height: 40
            radius: 20
            color: "#14ffffff"
            PageIcon { name: "find"; size: 15; x: 16; anchors.verticalCenter: parent.verticalCenter; colour: "#99f4f6f7" }
            PageField {
                id: words
                x: 41
                width: parent.width - 41 - 44
                height: 40
                hint: "Search artists"
                hintColour: "#99f4f6f7"
                color: "#f4f6f7"
                onTextChanged: {
                    vela.account("findArtists", text)
                    root.foundProblem = ""
                    // The last letters' artists stay until the next ones are there.
                    if (text.trim() !== "") return
                    root.fill(root.artists, true)
                    grid.contentY = grid.originY - grid.topMargin
                }
            }
            IconButton { visible: words.text !== ""; x: parent.width - 38; y: 4; icon: "clear"; size: 16; label: "Clear"; hoverBack: "transparent"; onClicked: { words.text = ""; words.forceActiveFocus() } }
        }

        GridView {
            id: grid
            property bool isStill: true
            readonly property int across: Math.max(1, Math.floor((parent.width - 120) / 140))
            // 8 more on the left: the ring around a picked one stands out.
            x: Math.round((parent.width - (across * 140 - 28)) / 2) - 8
            y: 206
            width: across * 140 + 8
            height: parent.height - y
            cellWidth: 140
            cellHeight: 165
            topMargin: 8
            bottomMargin: 110
            clip: true
            acceptedButtons: Qt.NoButton
            boundsBehavior: Flickable.StopAtBounds
            currentIndex: -1
            cacheBuffer: 600
            model: faces
            visible: faces.count > 0 && root.foundProblem === ""
            add: Transition { enabled: !grid.isStill; NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 350 } NumberAnimation { property: "scale"; from: 0.8; to: 1; duration: 350; easing.type: Easing.OutCubic } }
            displaced: Transition { enabled: !grid.isStill; NumberAnimation { properties: "x,y"; duration: 350; easing.type: Easing.OutCubic } NumberAnimation { properties: "opacity,scale"; to: 1; duration: 100 } }
            Scroll { view: grid }
            delegate: Item {
                id: artist
                required property string key
                required property string name
                required property string covers
                required property bool isPicked
                width: 120
                height: 141
                Accessible.role: Accessible.CheckBox
                Accessible.name: name
                Accessible.checked: isPicked
                Accessible.onPressAction: root.press(key, isPicked)
                Item {
                    x: 8
                    width: 112
                    height: 112
                    scale: press.pressed ? 0.96 : 1
                    Behavior on scale { NumberAnimation { duration: 120 } }
                    Collage { anchors.fill: parent; what: ({ kind: "artist", covers: artist.covers ? artist.covers.split("\n") : [] }) }
                    Rectangle { anchors.fill: parent; radius: 56; color: "#14ffffff"; visible: artistHover.hovered && !artist.isPicked }
                    Rectangle { anchors.fill: parent; anchors.margins: -5.5; radius: width / 2; color: "transparent"; border.width: 2.5; border.color: Chosen.accent; visible: artist.isPicked }
                    Rectangle {
                        x: 82
                        y: 82
                        width: 28
                        height: 28
                        radius: 14
                        color: Chosen.accent
                        visible: artist.isPicked
                        Icon { name: "check"; size: 13; ratio: 1; anchors.centerIn: parent; colour: "white" }
                    }
                }
                Label { x: 8; y: 121; width: 112; height: 20; horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter; elide: Text.ElideRight; text: artist.name; font.pixelSize: 14; font.weight: Font.Medium }
                HoverHandler { id: artistHover }
                MouseArea { id: press; cursorShape: Qt.PointingHandCursor; x: 8; width: 112; height: 141; onClicked: root.press(artist.key, artist.isPicked) }
            }
        }
        // Grey faces while they come.
        Grid {
            x: grid.x + 8
            y: 214
            columns: grid.across
            columnSpacing: 28
            rowSpacing: 24
            visible: faces.count === 0 && (root.isSearching ? root.foundProblem === "" : root.status === "loading")
            SequentialAnimation on opacity {
                running: root.page === "artists" && root.isOpen && faces.count === 0
                loops: Animation.Infinite
                NumberAnimation { from: 0.55; to: 1; duration: 800; easing.type: Easing.InOutQuad }
                NumberAnimation { from: 1; to: 0.55; duration: 800; easing.type: Easing.InOutQuad }
            }
            Repeater {
                model: grid.across * 3
                Item {
                    width: 112
                    height: 141
                    Rectangle { width: 112; height: 112; radius: 56; color: "#14ffffff" }
                    Rectangle { x: 20; y: 125; width: 72; height: 12; radius: 6; color: "#14ffffff" }
                }
            }
        }
        Line { y: 236; visible: root.isSearching && root.foundProblem !== ""; text: root.foundProblem }
        EmptyBlock {
            y: 320
            visible: !root.isSearching && root.status === "failed" && faces.count === 0
            title: "Couldn’t load artists"
            text: "Check your connection and try again."
            button: "Try again"
            onClicked: vela.account("loadArtists")
        }

        Rectangle {
            y: parent.height - 120
            width: parent.width
            height: 120
            radius: root.corner
            topLeftRadius: 0
            topRightRadius: 0
            gradient: Gradient {
                GradientStop { position: 0; color: "#00000000" }
                GradientStop { position: 0.55; color: "black" }
            }
        }
        // Nothing shines through the button while it is off.
        Rectangle { x: (parent.width - 370) / 2; y: parent.height - 24 - 50; width: 370; height: 50; radius: 25; color: "black" }
        SignIn.Wide {
            x: (parent.width - 370) / 2
            y: parent.height - 24 - 50
            text: root.count ? "Continue with " + root.count : "Continue"
            enabled: root.canGoOn
            onClicked: {
                vela.account("keepArtists")
                root.goBack()
            }
        }
    }
}
