import QtQuick
import QtQuick.Dialogs
import VelaWindow

/// Settings > Import music and its pages: how to get a file, what is in it, finding the songs, the list.
Item {
    id: root
    /// start, guide, file, lists, job
    property string page: "start"
    property string service: "spotify"
    readonly property var guide: guides[service]
    readonly property string title: page === "guide" ? guide.name : page === "file" ? file.service ?? "" : page === "lists" ? "Playlists" : page === "job" ? job.title ?? "" : "Import music"
    readonly property string line: page === "guide" ? "How to get your file." : page === "file" ? "In your file" : page === "lists" ? "Which of them come along."
        : page === "job" ? job.sub ?? "" : "From Spotify, Apple Music or YouTube Music."
    readonly property bool canGoBack: page !== "start"
    /// What Swift says: the messages "import" and "importJob".
    property var news: ({})
    property var job: ({})
    readonly property var file: news.file ?? ({})

    function goBack() { page === "lists" ? page = "file" : toStart() }
    function toStart() {
        page = "start"
        vela.importing("job")
    }
    function openGuide(service) {
        root.service = service
        page = "guide"
    }
    /// A new page begins at its top.
    onPageChanged: {
        if (page !== "start") link.focus = false
        start.contentY = 0
        help.contentY = 0
        if (page === "job") songs.toTop()
    }
    onVisibleChanged: if (!visible) vela.importing("leaveLink")
    Component.onCompleted: vela.importing("look")
    Component.onDestruction: vela.importing("leaveLink")

    Connections {
        target: vela
        function onMessage(m) {
            if (m.type === "import") {
                const isProblem = m.linkProblem.length > 0 && !(root.news.linkProblem ?? []).length
                root.news = m
                // The next paste takes its place.
                if (isProblem && root.page === "start") link.selectAll()
            }
            else if (m.type === "importGo" && root.visible && root.page !== "guide") {
                if (m.page === "job") link.text = ""
                root.page = m.page
            } else if (m.type === "importJob") {
                const isOther = m.id !== root.job.id
                // Found, added: the page's upper part is another one.
                const isNext = isOther || m.isFinding !== root.job.isFinding || m.isAdded !== root.job.isAdded
                if (isOther) rows.clear()
                root.fill(m.rows)
                root.job = m
                if (isNext) songs.toTop()
            }
        }
    }
    /// Only what is another changes, so that nothing jumps or flickers while songs come in.
    function fill(list) {
        const now = []
        for (let i = 0; i < list.length; i++) now.push({ row: JSON.stringify(list[i]) })
        const both = Math.min(now.length, rows.count)
        for (let i = 0; i < both; i++) if (rows.get(i).row !== now[i].row) rows.setProperty(i, "row", now[i].row)
        if (rows.count > now.length) rows.remove(now.length, rows.count - now.length)
        else if (now.length > both) rows.append(now.slice(both))
    }
    ListModel { id: rows }

    // MARK: The parts

    component Group: PageText { x: 2; height: 24; topPadding: 0; verticalAlignment: Text.AlignTop; size: 13; color: "#8a8a8a" }
    component Space: Item { width: 1 }
    component Foot: PageText { x: 2; width: parent.width - 4; verticalAlignment: Text.AlignTop; topPadding: 8; wrapMode: Text.Wrap; lineHeightMode: Text.FixedHeight; lineHeight: 17; size: 12; color: "#8a8a8a" }
    /// What went wrong in red, and what helps.
    component Problem: Column {
        property var words: []
        width: parent.width
        Foot { text: parent.words[0] ?? ""; color: "#ff453a" }
        Foot { topPadding: 0; text: parent.words[1] ?? "" }
    }
    component Pill: Rectangle {
        id: pill
        property alias text: words.text
        property bool isMain: false
        property bool isBig: false
        property bool isRed: false
        signal pressed
        width: words.implicitWidth + (isBig ? 52 : 28)
        height: isBig ? 40 : 30
        radius: height / 2
        opacity: enabled ? 1 : 0.4
        color: isMain ? over.hovered ? "white" : "#f4f6f7" : over.hovered ? "#464646" : "#3a3a3a"
        Accessible.role: Accessible.Button
        Accessible.name: text
        Accessible.onPressAction: pressed()
        PageText { id: words; anchors.centerIn: parent; size: pill.isBig ? 14 : 13; weight: pill.isBig ? 600 : 500; color: pill.isRed ? "#ff453a" : pill.isMain ? "#0b0c0d" : "white" }
        HoverHandler { id: over; enabled: pill.enabled }
        MouseArea { cursorShape: Qt.PointingHandCursor; anchors.fill: parent; onClicked: pill.pressed() }
    }
    component Busy: PageIcon {
        id: busy
        name: "wait"
        size: 18
        colour: "#9a9a9a"
        RotationAnimator on rotation { running: busy.visible; from: 0; to: 360; duration: 700; loops: Animation.Infinite }
    }
    /// A row of a card. What stands at its end goes inside.
    component Line: Item {
        id: line
        property string title
        property string text
        property string value
        property bool hasMore: false
        property bool canPress: hasMore
        default property alias control: place.data
        signal pressed
        width: parent.width
        height: text ? 58 : 46
        Accessible.role: canPress ? Accessible.Button : Accessible.StaticText
        Accessible.name: title + (text ? ", " + text : "") + (value ? ", " + value : "")
        Accessible.onPressAction: if (canPress) pressed()
        Rectangle { x: -16; width: parent.width + 32; height: parent.height; color: "#0affffff"; visible: line.canPress && lineOver.hovered }
        HoverHandler { id: lineOver }
        MouseArea { cursorShape: line.canPress ? Qt.PointingHandCursor : Qt.ArrowCursor; x: -16; width: parent.width + 32; height: parent.height; enabled: line.canPress; onClicked: line.pressed() }
        readonly property real room: (value ? end.x : more.visible ? more.x : place.children.length ? place.x : width) - 14
        PageText { y: line.text ? 10 : 14; width: line.room; height: 18; elide: Text.ElideRight; text: line.title; size: 14; weight: 500 }
        PageText { visible: line.text !== ""; y: 31; width: line.room; height: 17; elide: Text.ElideRight; text: line.text; size: 12; color: "#8e8e8e" }
        PageText { id: end; visible: text !== ""; x: (more.visible ? more.x - 14 : line.width) - width; height: line.height; text: line.value; size: 13; color: "#9c9c9c" }
        Icon { id: more; visible: line.hasMore; name: "forward"; size: 8; ratio: 0.563; x: line.width - 8; anchors.verticalCenter: parent.verticalCenter; colour: "#9c9c9c" }
        Item { id: place; x: line.width - childrenRect.width; y: (line.height - childrenRect.height) / 2; width: childrenRect.width; height: childrenRect.height }
    }
    /// A page that scrolls.
    component Page: Flickable {
        id: view
        default property alias parts: column.data
        anchors.fill: parent
        contentHeight: column.height + 32
        acceptedButtons: Qt.NoButton
        boundsBehavior: Flickable.StopAtBounds
        clip: true
        Column { id: column; x: 20; y: 8; width: view.width - 40 }
        Scroll { view: view }
    }

    // MARK: The first page

    FileDialog {
        id: files
        title: "Choose a file"
        fileMode: FileDialog.OpenFiles
        nameFilters: ["Files of a service (*.zip *.json *.csv *.html *.htm *.txt)", "All files (*)"]
        onAccepted: root.read(selectedFiles)
    }
    function read(list) {
        const all = []
        for (const file of list) all.push(file.toString())
        if (all.length) vela.importing("files", all.join("\n"))
    }
    function openLink() {
        const text = link.text.trim()
        if (!text || news.isOpening) return
        vela.importing("link", text)
        // As drawn: the address without "https://".
        link.text = text.slice(text.indexOf("://") < 0 ? 0 : text.indexOf("://") + 3)
        link.cursorPosition = 0
    }

    Page {
        id: start
        visible: root.page === "start"
        Group { text: "Not finished"; visible: open.visible }
        SettingsPanel.Card {
            id: open
            visible: jobs.count > 0
            Repeater {
                id: jobs
                model: root.news.jobs ?? []
                Line {
                    required property var modelData
                    title: modelData.name
                    text: modelData.line
                    hasMore: true
                    onPressed: {
                        vela.importing("job", modelData.id)
                        root.page = "job"
                    }
                }
            }
        }
        Space { height: 20; visible: open.visible }
        Group { text: "Playlist by link" }
        Rectangle {
            width: parent.width
            height: 54
            radius: 14
            color: "#2b2b2b"
            Rectangle {
                x: 10
                y: 9
                width: parent.width - 20 - go.width - 10
                height: 36
                radius: 10
                color: "#1b1b1b"
                PageField {
                    id: link
                    property int before: 0
                    x: 12
                    width: parent.width - 24
                    height: 36
                    size: 14
                    hint: "Paste a link"
                    hintColour: "#7d7d7d"
                    enabled: !root.news.isOpening
                    onAccepted: root.openLink()
                    // Pasted: starts by itself, as on the iPhone.
                    onTyped: if (text.length - before > 8) Qt.callLater(root.openLink)
                    onTextChanged: {
                        if (text === "" && before) vela.importing("leaveLink")
                        Qt.callLater(() => before = text.length)
                    }
                }
            }
            Pill { id: go; x: parent.width - 10 - width; y: 12; text: "Continue"; isMain: true; visible: !root.news.isOpening; enabled: link.text.trim() !== ""; onPressed: root.openLink() }
            Busy { visible: root.news.isOpening ?? false; x: go.x + (go.width - 18) / 2; y: 18 }
        }
        Problem { visible: words.length > 0; words: root.news.linkProblem ?? [] }
        Foot { visible: !(root.news.linkProblem ?? []).length; text: "The playlist has to be public." }

        Space { height: 20 }
        Group { text: "Everything else" }
        SettingsPanel.Card {
            Line {
                title: "Choose a file"
                text: "Liked songs, playlists and listening history, from the file the service sends you."
                Pill { text: "Choose a file"; visible: !root.news.isReading; onPressed: files.open() }
                Busy { visible: root.news.isReading ?? false }
            }
        }
        Problem { visible: words.length > 0; words: root.news.fileProblem ?? [] }
        Foot { visible: !(root.news.fileProblem ?? []).length; text: "You can also drop the file anywhere on this page." }

        Space { height: 20 }
        Group { text: "Get your file" }
        SettingsPanel.Card {
            Repeater {
                model: ["spotify", "apple", "youtube"]
                Line { required property string modelData; title: root.guides[modelData].name; hasMore: true; onPressed: root.openGuide(modelData) }
            }
        }
        Foot { text: "You ask for it on their website. It can take a few days." }

        Space { height: 20; visible: history.visible }
        Group { text: "Imported history"; visible: history.visible }
        SettingsPanel.Card {
            id: history
            visible: past.count > 0
            Repeater {
                id: past
                model: root.news.history ?? []
                Line {
                    id: from
                    required property var modelData
                    title: modelData.name
                    text: modelData.line
                    Pill {
                        text: "Remove"
                        isRed: true
                        onPressed: {
                            const service = from.modelData.service
                            Pop.asks("Remove your " + from.modelData.name + " history?", "Only the imported plays go. Playlists, liked songs and what you played in Vela stay.",
                                     "Remove", "Cancel", () => vela.importing("removeHistory", service))
                        }
                    }
                }
            }
        }
    }
    DropArea {
        id: drop
        anchors.fill: parent
        enabled: root.page === "start" && !root.news.isReading
        readonly property string portal: "application/vnd.portal.filetransfer"
        onEntered: event => event.accepted = event.hasUrls || event.formats.includes(portal)
        onDropped: event => {
            // An installed Vela only sees dropped files that the desktop hands over by a key.
            const given = event.formats.includes(portal) ? vela.dropped(event.getDataAsArrayBuffer(portal)) : []
            root.read(given.length ? given : event.urls)
            event.accept(Qt.CopyAction)
        }
        Rectangle { anchors.fill: parent; anchors.margins: 6; radius: 14; color: "transparent"; border.width: 2; border.color: Chosen.accent; visible: drop.containsDrag }
    }

    // MARK: Getting the file

    readonly property var guides: ({
        spotify: { name: "Spotify", steps: ["Sign in on Spotify’s privacy page.", "Under Download your data, tick <b>Account data</b> and <b>Extended streaming history</b>.",
                "Spotify emails you. Confirm it there.", "Later it emails you a link for each file. Save the files on your computer.", "Choose each one under Import music."],
            button: "Open Spotify’s page", address: "https://www.spotify.com/account/privacy/",
            note: "Account data has your playlists, liked songs and the last year of listening. Extended streaming history has all of it since you joined." },
        apple: { name: "Apple Music", steps: ["Sign in at privacy.apple.com.", "Click <b>Request a copy of your data</b>.", "Tick <b>Apple Media Services information</b>, then Continue.",
                "Apple tells you when it’s ready. Download it within 14 days.", "Choose the file under Import music."],
            button: "Open Apple’s page", address: "https://privacy.apple.com", note: "The file has your library, your playlists and what you listened to." },
        youtube: { name: "YouTube Music", steps: ["Sign in at takeout.google.com.", "Deselect all, then tick only <b>YouTube and YouTube Music</b>.",
                "Under <b>Multiple formats</b>, set history to <b>JSON</b>.", "Create the export. Google emails you a link that works for about 7 days.", "Choose the file under Import music."],
            button: "Open Google’s page", address: "https://takeout.google.com",
            note: "The file has your playlists, your library and what you listened to. Google doesn’t say how long you listened, so these plays have no minutes." }
    })
    Page {
        id: help
        visible: root.page === "guide"
        Rectangle {
            width: parent.width
            height: steps.height + 16
            radius: 14
            color: "#2b2b2b"
            Column {
                id: steps
                x: 16
                y: 8
                width: parent.width - 32
                Repeater {
                    model: root.guide.steps
                    Item {
                        id: step
                        required property int index
                        required property string modelData
                        width: steps.width
                        height: Math.max(24, words.height) + 18
                        Rectangle {
                            y: 9
                            width: 24
                            height: 24
                            radius: 12
                            color: "#3a3a3a"
                            PageText { anchors.centerIn: parent; text: step.index + 1; size: 12; weight: 600 }
                        }
                        // The font with separate weights: a word in it can be bold.
                        Label { id: words; x: 38; y: 9; width: parent.width - 38; wrapMode: Text.Wrap; textFormat: Text.StyledText; lineHeightMode: Text.FixedHeight; lineHeight: 22; text: step.modelData; color: "white"; font.pixelSize: 14 }
                    }
                }
            }
        }
        Space { height: 16 }
        Pill { text: root.guide.button; isMain: true; isBig: true; onPressed: Qt.openUrlExternally(root.guide.address) }
        Foot { topPadding: 14; text: root.guide.note }
        Foot { text: "You sign in with " + ({ spotify: "Spotify", apple: "Apple", youtube: "Google" })[root.service] + ", in your browser. Vela never sees your password." }
    }

    // MARK: In your file

    Page {
        visible: root.page === "file"
        SettingsPanel.Card {
            Line { visible: root.file.line !== undefined; title: "Playlists"; text: root.file.line ?? ""; value: root.file.value ?? ""; hasMore: true; onPressed: root.page = "lists" }
            Repeater {
                model: ["liked", "plays"].filter(name => root.file[name] !== undefined)
                Line {
                    id: part
                    required property string modelData
                    readonly property var what: root.file[modelData] ?? ({})
                    title: what.title ?? ""
                    text: what.line ?? ""
                    SettingsPanel.Switch { label: part.title; isOn: part.what.isOn ?? false; onPressed: vela.importing(part.modelData) }
                }
            }
        }
        Foot { text: "Only adds what’s missing. Nothing in Vela is changed or removed." }
        Space { height: 16 }
        Pill { text: "Continue"; isMain: true; isBig: true; enabled: root.file.canGoOn ?? false; onPressed: vela.importing("startFile") }
        Foot { visible: text !== ""; topPadding: 14; text: root.file.unread ?? "" }
    }
    ListView {
        id: lists
        visible: root.page === "lists"
        anchors.fill: parent
        clip: true
        acceptedButtons: Qt.NoButton
        boundsBehavior: Flickable.StopAtBounds
        // Their number: a switched one doesn't move the page.
        model: root.file.lists ? root.file.lists.length + 1 : 0
        header: Item { width: 1; height: 8 }
        footer: Item { width: 1; height: 24 }
        Scroll { view: lists }
        delegate: Item {
            id: choice
            required property int index
            readonly property bool isFirst: index === 0
            readonly property bool isLast: index === lists.count - 1
            readonly property var what: isFirst ? { name: "All playlists", songs: "", isChosen: root.file.value === "All" } : root.file.lists?.[index - 1] ?? {}
            width: lists.width
            height: 46 + (isFirst ? 4 : 0) + (isLast ? 4 : 0)
            Rectangle {
                x: 20
                width: parent.width - 40
                height: parent.height
                color: "#2b2b2b"
                topLeftRadius: choice.isFirst ? 14 : 0
                topRightRadius: topLeftRadius
                bottomLeftRadius: choice.isLast ? 14 : 0
                bottomRightRadius: bottomLeftRadius
                Line {
                    x: 16
                    y: choice.isFirst ? 4 : 0
                    width: parent.width - 32
                    title: choice.what.name ?? ""
                    canPress: true
                    Accessible.role: Accessible.CheckBox
                    Accessible.checked: choice.what.isChosen ?? false
                    onPressed: vela.importing("list", choice.isFirst ? "all" : String(choice.index - 1))
                    Item {
                        width: count.implicitWidth + 30
                        height: 18
                        PageText { id: count; height: 18; text: choice.what.songs ?? ""; size: 13; color: "#9c9c9c" }
                        PageIcon { x: parent.width - 16; y: 2; name: "check"; size: 14; colour: Chosen.accent; visible: choice.what.isChosen ?? false }
                    }
                }
            }
        }
    }

    // MARK: Finding the songs, and the list

    function cancel() {
        const leave = () => {
            vela.importing("remove")
            page = "start"
        }
        // A link is quickly pasted again; a file has to be looked for.
        if (!job.isFromFile) return leave()
        Pop.asks("Cancel this import?", "Nothing is added. You can choose the file again later.", "Cancel import", "Keep going", leave)
    }
    ListView {
        id: songs
        visible: root.page === "job"
        x: 12
        width: parent.width - 24
        height: parent.height
        clip: true
        acceptedButtons: Qt.NoButton
        boundsBehavior: Flickable.StopAtBounds
        model: rows
        cacheBuffer: 400
        // The list holds its songs where they are when the part above them grows; at the top the page stays at the top.
        property real begin: 0
        function toTop() { contentY = originY }
        onOriginYChanged: {
            if (Math.abs(contentY - begin) < 1) contentY = originY
            begin = originY
        }
        Scroll { view: songs }
        header: Column {
            x: 8
            width: songs.width - 16
            Space { height: 8 }
            Rectangle {
                visible: root.job.isFinding ?? false
                width: parent.width
                height: 63
                radius: 14
                color: "#2b2b2b"
                PageText { x: 16; y: 16; height: 17; text: "Finding songs"; size: 14; weight: 500 }
                PageText { x: parent.width - 16 - width; y: 16; height: 17; text: root.job.done ?? ""; size: 13; color: "#9c9c9c"; font.features: { "tnum": 1 } }
                Rectangle {
                    x: 16
                    y: 43
                    width: parent.width - 32
                    height: 4
                    radius: 2
                    color: "#24ffffff"
                    Rectangle { width: Math.max(4, parent.width * (root.job.part ?? 0)); height: 4; radius: 2; color: Chosen.accent; Behavior on width { enabled: songs.visible; NumberAnimation { duration: 250 } } }
                }
            }
            Row {
                id: tiles
                visible: (root.job.tiles ?? []).length > 0
                spacing: 10
                bottomPadding: 14
                Repeater {
                    model: root.job.tiles ?? []
                    Rectangle {
                        required property var modelData
                        width: (songs.width - 16 - 20) / 3
                        height: 64
                        radius: 14
                        color: "#2b2b2b"
                        PageText { x: 16; y: 12; height: 25; text: parent.modelData[0]; size: 20; weight: 700 }
                        PageText { x: 16; y: 37; height: 15; text: parent.modelData[1]; size: 12; color: "#8e8e8e" }
                    }
                }
            }
            Pill {
                visible: !(root.job.isFinding ?? false) && text !== ""
                text: root.job.button ?? ""
                isMain: true
                isBig: true
                onPressed: {
                    if (!root.job.isAdded) vela.importing("add")
                    else if (root.job.playlist) Pop.went("mine", root.job.playlist, { title: root.job.title })
                    else Pop.went("library", "", {})
                }
            }
            Space { height: 14; visible: cut.visible }
            Rectangle {
                id: cut
                visible: (root.job.cut ?? "") !== ""
                width: parent.width
                height: limit.height + 46 + 24
                radius: 14
                color: "#2b2b2b"
                PageText { id: limit; x: 16; y: 14; width: parent.width - 32; wrapMode: Text.Wrap; lineHeightMode: Text.FixedHeight; lineHeight: 20; text: root.job.cut ?? ""; size: 14 }
                Line { x: 16; y: limit.height + 20; width: parent.width - 32; title: "Get your file"; hasMore: true; onPressed: root.openGuide(root.job.service) }
            }
            Foot { visible: text !== ""; topPadding: root.job.isFinding ? 8 : 12; text: root.job.foot ?? "" }
        }
        footer: Item {
            width: songs.width
            height: end.visible ? 30 + 16 + 24 : 24
            Pill {
                id: end
                x: 8
                y: 16
                visible: !(root.job.isAdded ?? false) || (root.job.canLeaveOut ?? false)
                isRed: true
                text: root.job.isAdded ? "Leave out the rest" : "Cancel import"
                onPressed: {
                    if (!root.job.isAdded) return root.cancel()
                    vela.importing("remove")
                    root.page = "start"
                }
            }
        }
        delegate: Item {
            id: song
            required property string row
            readonly property var what: JSON.parse(row)
            readonly property bool isLabel: what.label !== undefined
            readonly property bool canPick: what.choices !== undefined
            readonly property var cover: what.cover ?? ""
            readonly property var grid: what.grid ?? []
            readonly property bool hasCover: cover !== "" || grid.length > 0
            width: songs.width
            height: isLabel ? 44 : 56
            opacity: what.isDim ? 0.35 : 1
            Accessible.role: canPick ? Accessible.Button : Accessible.StaticText
            Accessible.name: what.label ?? what.title + ", " + what.line
            Accessible.onPressAction: if (canPick) Pop.whichAsked(what)
            Group { x: 10; y: 20; visible: song.isLabel; text: song.what.label ?? "" }
            Rectangle { anchors.fill: parent; radius: 8; color: "#14ffffff"; visible: !song.isLabel && !song.what.isDim && songOver.hovered }
            HoverHandler { id: songOver }
            MouseArea { cursorShape: song.canPick ? Qt.PointingHandCursor : Qt.ArrowCursor; anchors.fill: parent; enabled: song.canPick; onClicked: Pop.whichAsked(song.what) }
            Rectangle {
                x: 8
                y: 8
                width: 40
                height: 40
                radius: 6
                color: "#14ffffff"
                visible: !song.isLabel && !song.hasCover
                PageIcon { name: "disc"; size: 18; colour: "#59ffffff"; anchors.centerIn: parent }
            }
            Collage { x: 8; y: 8; width: 40; height: 40; visible: song.hasCover; what: ({ covers: vela.covers(song.cover, 40), grid: song.grid.map(one => vela.covers(one, 20)) }) }
            readonly property real room: (time.visible ? time.x : tick.visible ? tick.x : more.visible ? more.x : width - 8) - 14 - 62
            PageText { visible: !song.isLabel; x: 62; y: 10; width: song.room; height: 18; elide: Text.ElideRight; text: song.what.title ?? ""; size: 14; weight: 500 }
            PageText { visible: !song.isLabel; x: 62; y: 28; width: song.room; height: 17; elide: Text.ElideRight; text: song.what.line ?? ""; size: 13; color: "#9a9a9a" }
            PageText { id: time; visible: text !== ""; x: parent.width - 8 - width; height: 56; text: song.what.length ?? ""; size: 13; color: "#8cf4f6f7"; font.features: { "tnum": 1 } }
            PageIcon { id: tick; visible: song.what.isTicked ?? false; x: parent.width - 22; y: 21; name: "check"; size: 14; colour: Chosen.accent }
            Icon { id: more; visible: song.canPick && !time.visible; name: "forward"; size: 8; ratio: 0.563; x: parent.width - 16; anchors.verticalCenter: parent.verticalCenter; colour: "#9ef4f6f7" }
        }
    }
}
