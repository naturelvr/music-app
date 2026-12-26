import QtQuick
import VelaWindow
import QtQuick.Effects

Window {
    id: window
    width: 1200
    height: 780
    minimumWidth: 1120
    minimumHeight: 700
    visible: true
    title: look.name
    color: "transparent"
    flags: Qt.Window | Qt.FramelessWindowHint

    readonly property bool isFull: visibility === Window.Maximized || visibility === Window.FullScreen
    readonly property real corner: isFull ? 0 : 12
    readonly property bool isWide: width > 1400

    // MARK: The pages, as steps to go back and forward on

    property int step: 0
    property string page: "home"
    function show(page, id, known) {
        big.close()
        closePanels()
        const now = steps.get(step)
        if (now.page === page && now.key === id) return
        if (steps.count > step + 1) steps.remove(step + 1, steps.count - step - 1)
        steps.append({ page: page, key: id, title: known.title ?? "", covers: (known.covers ?? []).join("\n"),
                       grid: known.grid ? JSON.stringify(known.grid) : "" })
        go(step + 1)
    }
    function go(to) {
        closePanels()
        step = to
        page = steps.get(to).page
    }
    function closePanels() {
        search.close()
        settings.close()
    }
    /// One of the places at the side. Search and Settings lie over the page.
    function choose(place) {
        if (place === "account" && Mine.isIn) {
            closePanels()
            return settings.open("Account")
        }
        if (place !== "search" && place !== "settings") return show(place, "", {})
        const panel = place === "search" ? search : settings, wasOpen = panel.isOpen
        closePanels()
        if (!wasOpen) panel.open()
    }
    /// Leaves out the pages of a playlist that is gone, or its page for editing (`only`).
    function forget(id, only) {
        const isHere = steps.get(step).key === id && (!only || page === only)
        for (let i = steps.count - 1; i > 0; i--) {
            const old = steps.get(i)
            if (old.key !== id || !(only ? [only] : ["mine", "edit"]).includes(old.page)) continue
            steps.remove(i)
            if (i <= step) step -= 1
        }
        page = steps.get(step).page
        return isHere
    }
    ListModel { id: steps; ListElement { page: "home"; key: ""; title: ""; covers: ""; grid: "" } }
    Connections {
        target: Pop
        // During the first start the library waits: back to "Bring your music".
        function onWent(kind, id, known) { first.isOpen ? settings.close() : window.show(kind, id, known) }
        function onImportAsked() { settings.open("Import music") }
        function onWhichAsked(row) { which.open(row) }
        function onAsks(title, text, yes, no, run) { question.ask(title, text, yes, run, no) }
        function onArtistsAsked() { first.openAlone() }
        function onEdited(id) { window.show("edit", id, {}) }
        function onDetailed(id) { details.open(id) }
        function onNamed(song) {
            window.show("library", "", {})
            window.closePanels()
            pages.itemAt(window.step).item.name(song)
        }
        function onDeleted(id) {
            const name = Mine.lists.find(list => list.id === id)?.name ?? ""
            question.ask("Delete playlist?", "“" + name + "” will be deleted from your Library. This can’t be undone.", "Delete", () => {
                vela.change("delete", id)
                if (window.forget(id)) window.show("library", "", {})
            })
        }
    }
    Connections {
        target: vela
        function onMessage(m) {
            if (m.type === "copy") vela.copy(m.text)
            if (m.type !== "signingOut" || !settings.isOpen) return
            question.ask("Sign out?", m.isSaved ? "Your library is saved. It leaves this computer and comes back when you sign in again."
                                                : "Your last changes couldn’t be saved. If you sign out now, they’re gone. The rest comes back when you sign in again.",
                         "Sign out", () => vela.account("signOut"))
        }
    }
    property var ownLists: []
    // Someone else, or nobody: from Home again.
    Connections {
        target: Mine
        /// A playlist that was deleted on another device takes its pages along.
        function onLibraryCame() {
            const now = Mine.lists.map(list => list.id)
            const gone = window.ownLists.filter(id => !now.includes(id))
            window.ownLists = now
            for (const id of gone) {
                if (details.playlist === id) details.close()
                if (window.forget(id)) window.show("library", "", {})
            }
        }
        function onIsInChanged() {
            window.closePanels()
            which.close()
            big.close()
            steps.clear()
            steps.append({ page: "home", key: "", title: "", covers: "", grid: "" })
            window.go(0)
        }
        // Without Vela's server everything begins with the search.
        function onCoverChanged() { if (Mine.cover === "none" && !Mine.isOffered) search.open() }
    }
    // The window is used again: whether the iPhone changed something.
    onActiveChanged: if (active) vela.account("look")
    function grow() { isFull ? showNormal() : showMaximized() }

    property bool isQueueOpen: false

    Item {
        id: stage
        anchors.fill: parent

        // Stays sharp at the edge while the rest is blurred.
        Rectangle { anchors.fill: parent; radius: window.corner; color: "black"; visible: frame.visible }
        Item {
            id: frame
            anchors.fill: parent
            visible: !big.isCovering
            layer.enabled: settings.visible
            layer.effect: MultiEffect { autoPaddingEnabled: false; blurEnabled: true; blur: 0.5 * settings.opacity; blurMax: 24 }
            Rectangle { anchors.fill: parent; radius: window.corner; color: "black" }

            // No title bar: the strip at the top moves the window.
            Item {
                width: parent.width
                height: 38
                DragHandler { target: null; onActiveChanged: if (active) window.startSystemMove() }
                TapHandler { onDoubleTapped: window.grow() }
            }

            Item {
                id: panel
                x: 68
                y: 38
                width: parent.width - 68 - space
                height: parent.height - 38 - 76
                readonly property real queueWidth: window.isWide ? 452 : 360
                property real space: window.isQueueOpen ? queueWidth : 6
                Behavior on space { enabled: frame.visible; NumberAnimation { duration: 220; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.3, 0.9, 0.3, 1, 1, 1] } }
                clip: true
                Rectangle { anchors.fill: parent; color: "#121416" }
                // The pages near this one stay as they were left.
                Repeater {
                    id: pages
                    model: steps
                    Loader {
                        id: place
                        required property int index
                        required property string page
                        required property string key
                        required property string title
                        required property string covers
                        required property string grid
                        readonly property var known: ({ title: title, covers: covers ? covers.split("\n") : [], grid: grid ? JSON.parse(grid) : undefined })
                        anchors.fill: parent
                        visible: index === window.step
                        active: Math.abs(index - window.step) <= 5
                        Component.onCompleted: {
                            if (page === "artist") setSource("ArtistPage.qml", { page: key, known: known })
                            else if (["album", "playlist", "mine", "liked", "likedby", "mix"].includes(page)) setSource("ListPage.qml", { kind: page, page: key, known: known })
                            else if (page === "edit") setSource("EditPage.qml", { page: key, known: known })
                            else if (Mine.isIn && page !== "account") setSource(page === "home" ? "HomePage.qml" : "LibraryPage.qml")
                            else setSource("LaterPage.qml", { page: page })
                        }
                        Connections { target: place.page === "edit" ? place.item : null; ignoreUnknownSignals: true; function onFinished() { window.forget(place.key, "edit") } }
                    }
                }
                // The frame's black over the corners.
                Rectangle { anchors.fill: parent; anchors.margins: -20; radius: 34; color: "transparent"; border.width: 20; border.color: "black" }
            }
            QueueList {
                readonly property real part: (panel.space - 6) / (panel.queueWidth - 6)
                x: parent.width - width * part
                y: 38
                width: panel.queueWidth
                height: panel.height
                opacity: part
                visible: part > 0
            }

            component Arrow: IconButton { y: 5; width: 28; height: 28; size: 8.7; ratio: 0.563; colour: "#f4f6f7"; hoverBack: "#1affffff" }
            Arrow { x: 75; icon: "back"; label: "Back"; enabled: window.step > 0; opacity: enabled ? 1 : 0.28; onClicked: window.go(window.step - 1) }
            Arrow { x: 103; icon: "forward"; label: "Forward"; enabled: window.step < steps.count - 1; opacity: enabled ? 1 : 0.28; onClicked: window.go(window.step + 1) }
            component Frame: IconButton { y: 5; width: 28; height: 28; colour: "#f4f6f7"; hoverBack: "#1affffff" }
            Frame { x: parent.width - 74; icon: "line"; size: 12; label: "Minimise"; onClicked: window.showMinimized() }
            Frame { x: parent.width - 38; icon: "cross"; size: 11; label: "Close"; onClicked: window.close() }

            Bar {
                x: 68
                y: parent.height - 72
                width: parent.width - 74
                isQueueOpen: window.isQueueOpen
                onOpened: {
                    window.closePanels()
                    big.open()
                }
                onQueuePressed: window.isQueueOpen = !window.isQueueOpen
            }
            Side {
                height: parent.height
                page: settings.isOpen ? "settings" : search.isOpen ? "search" : ["home", "library", "account"].includes(window.page) ? window.page : ["mine", "liked", "edit"].includes(window.page) ? "library" : ""
                onChosen: page => window.choose(page)
            }
        }
        SearchBox { id: search; anchors.fill: parent }

        BigPlayer { id: big; width: parent.width; height: parent.height; corner: window.corner }
    }
    SignIn { id: door; anchors.fill: parent; corner: window.corner }
    FirstStart {
        id: first
        anchors.fill: parent
        corner: window.corner
        layer.enabled: settings.visible && visible
        layer.effect: MultiEffect { autoPaddingEnabled: false; blurEnabled: true; blur: 0.5 * settings.opacity; blurMax: 24 }
    }
    SettingsPanel { id: settings; anchors.fill: parent; onLeaves: vela.account("askToSignOut") }
    DetailsPanel { id: details; anchors.fill: parent }
    WhichPanel { id: which; anchors.fill: parent }
    Question { id: question; anchors.fill: parent }
    PopMenu { id: menu; anchors.fill: parent; behind: stage }
    SmallMenu { id: small; anchors.fill: parent }

    // Lies over everything and only watches: a press next to the field ends typing.
    readonly property bool isTyping: activeFocusItem instanceof TextInput || activeFocusItem instanceof TextEdit
    Item {
        anchors.fill: parent
        PointHandler {
            onActiveChanged: {
                if (!active || !window.isTyping) return
                const field = window.activeFocusItem
                if (!field.contains(field.mapFromItem(null, point.scenePosition))) field.focus = false
            }
        }
    }

    // The edges make the window bigger and smaller.
    Repeater {
        model: window.isFull ? [] : [Qt.LeftEdge, Qt.RightEdge, Qt.TopEdge, Qt.BottomEdge, Qt.TopEdge | Qt.LeftEdge, Qt.TopEdge | Qt.RightEdge,
                                     Qt.BottomEdge | Qt.LeftEdge, Qt.BottomEdge | Qt.RightEdge]
        MouseArea {
            required property int modelData
            readonly property bool isLeft: modelData & Qt.LeftEdge
            readonly property bool isRight: modelData & Qt.RightEdge
            readonly property bool isTop: modelData & Qt.TopEdge
            readonly property bool isBottom: modelData & Qt.BottomEdge
            readonly property bool isCorner: (isLeft || isRight) && (isTop || isBottom)
            x: isRight ? window.width - width : isLeft ? 0 : 10
            y: isBottom ? window.height - height : isTop ? 0 : 10
            width: isCorner ? 10 : isLeft || isRight ? 4 : window.width - 20
            height: isCorner ? 10 : isTop || isBottom ? 4 : window.height - 20
            cursorShape: isCorner ? (isLeft === isTop ? Qt.SizeFDiagCursor : Qt.SizeBDiagCursor) : isLeft || isRight ? Qt.SizeHorCursor : Qt.SizeVerCursor
            onPressed: window.startSystemResize(modelData)
        }
    }

    Shortcut { sequence: "Space"; enabled: !window.isTyping && !door.isOpen && !first.isOpen; onActivated: Now.toggle() }
    // One press, one jump: held down it would run through the song in a second.
    Shortcut { sequence: "Left"; autoRepeat: false; enabled: !window.isTyping && !door.isOpen && !first.isOpen; onActivated: Now.jump(-5) }
    Shortcut { sequence: "Right"; autoRepeat: false; enabled: !window.isTyping && !door.isOpen && !first.isOpen; onActivated: Now.jump(5) }
    Shortcut {
        sequence: "Escape"
        enabled: first.canGoBack && first.isOpen || question.isOpen || which.isOpen || details.isOpen || menu.isOpen || small.isOpen || big.isOpen || search.isOpen || settings.isOpen
        onActivated: {
            if (question.isOpen) question.close()
            else if (which.isOpen) which.close()
            else if (first.isOpen && !settings.isOpen) first.stepBack()
            else if (menu.isOpen) menu.close()
            else if (details.isOpen) details.close()
            else if (small.isOpen) small.close()
            else if (big.isOpen) big.close()
            else window.closePanels()
        }
    }
}
