import QtQuick
import VelaWindow

/// Welcome and signing in, over the whole window, and "Hi" while the library comes in.
Item {
    id: root
    property real corner: 12
    readonly property bool isOpen: Mine.cover === "welcome" || Mine.cover === "greeting"
    /// welcome, google, create, signin, code, password, hello
    property string page: "welcome"
    /// Where Back goes from the code: "create" or "signin".
    property string before: "create"
    property bool isBusy: false
    property string problem: ""
    property string rest: ""
    property bool isTaken: false
    property string codeEmail: ""
    /// Seconds until a code can be sent again.
    property int wait: 0

    visible: opacity > 0
    enabled: isOpen
    opacity: isOpen ? 1 : 0
    Behavior on opacity { NumberAnimation { duration: 250; easing.type: Easing.OutQuad } }

    function go(to) {
        clear()
        page = to
        focusField()
    }
    function clear() {
        problem = ""
        rest = ""
        isTaken = false
    }
    function focusField() {
        const field = { create: email.text ? secret : email, signin: email.text ? secret : email, password: secret, code: code }[page]
        if (field) Qt.callLater(() => field.forceActiveFocus())
    }
    function goBack() {
        if (page === "google") vela.account("stopGoogle")
        if (page === "code") vela.account("leftCode")
        go(page === "code" || page === "password" ? before : page === "signin" ? "create" : "welcome")
    }
    readonly property bool isEmail: /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email.text.trim())
    readonly property bool canSend: page === "signin" ? isEmail && secret.text !== "" : page === "password" ? secret.text.length >= 8 : isEmail && secret.text.length >= 8
    function send() {
        if (isBusy || !canSend) return
        if (page === "password") vela.account("newPassword", secret.text)
        else vela.account(page === "signin" ? "signIn" : "create", email.text, secret.text)
    }
    function forget() {
        email.text = ""
        secret.text = ""
        code.text = ""
    }

    Connections {
        target: Mine
        function onCoverChanged() {
            if (Mine.cover === "greeting") {
                root.page = "hello"
                root.forget()
            } else if (Mine.cover === "welcome") {
                root.forget()
                root.go("welcome")
            } else if (Mine.cover === "none") {
                root.forget()
            }
        }
        function onFormCame(m) {
            // The mail went out while the page was already open.
            if (m.isWait) return root.wait = m.wait
            root.isBusy = m.isBusy
            root.problem = m.problem
            root.rest = m.rest
            root.isTaken = m.isTaken
            if (m.isBusy) return
            if (m.isWrongCode) code.text = ""
            root.codeEmail = m.email
            root.wait = m.wait
            if (m.next === "code" && root.page !== "code") {
                root.before = root.page
                code.text = ""
                root.page = "code"
                root.focusField()
            } else if (m.next === "back") {
                // No mail came of it: the problem stands where it was asked for.
                if (root.page === "code") root.page = root.before
                root.focusField()
            } else if (m.next === "password") {
                secret.text = ""
                root.page = "password"
                root.focusField()
            } else if (root.page === "google") {
                root.page = "welcome"
            }
        }
    }
    Timer { interval: 1000; repeat: true; running: root.wait > 0; onTriggered: root.wait -= 1 }

    Rectangle { anchors.fill: parent; radius: root.corner; color: "black" }
    MouseArea { anchors.fill: parent; cursorShape: Qt.ArrowCursor; hoverEnabled: true; acceptedButtons: Qt.AllButtons; onWheel: wheel => wheel.accepted = true }
    Item {
        width: parent.width
        height: 38
        DragHandler { target: null; onActiveChanged: if (active) root.Window.window.startSystemMove() }
        TapHandler { onDoubleTapped: root.Window.window.grow() }
    }
    IconButton { x: parent.width - 74; y: 5; width: 28; height: 28; colour: "#f4f6f7"; hoverBack: "#1affffff"; icon: "line"; size: 12; label: "Minimise"; onClicked: root.Window.window.showMinimized() }
    IconButton { x: parent.width - 38; y: 5; width: 28; height: 28; colour: "#f4f6f7"; hoverBack: "#1affffff"; icon: "cross"; size: 11; label: "Close"; onClicked: root.Window.window.close() }

    Rectangle {
        x: 16
        y: 16
        width: 44
        height: 44
        radius: 22
        visible: root.page !== "welcome" && root.page !== "hello"
        color: backHover.hovered ? "#2effffff" : "#1affffff"
        border.width: 1
        border.color: "#2effffff"
        Accessible.role: Accessible.Button
        Accessible.name: "Back"
        Accessible.onPressAction: root.goBack()
        Icon { name: "back"; size: 10.5; ratio: 0.563; x: 15; anchors.verticalCenter: parent.verticalCenter }
        HoverHandler { id: backHover }
        MouseArea { cursorShape: Qt.PointingHandCursor; anchors.fill: parent; onClicked: root.goBack() }
    }

    // MARK: The parts

    component Title: Label { width: parent ? parent.width : 0; height: 34; leftPadding: 4; verticalAlignment: Text.AlignVCenter; font.family: look.title; font.weight: Font.Bold; font.pixelSize: 27; font.letterSpacing: -0.2 }
    component Line: Label { width: parent ? parent.width : 0; leftPadding: 4; color: "#b3f4f6f7"; font.pixelSize: 15; lineHeightMode: Text.FixedHeight; lineHeight: 20; wrapMode: Text.Wrap }
    component Wide: Rectangle {
        id: wide
        property alias text: words.text
        property bool isGrey: false
        property bool isGoogle: false
        /// What was asked for is on its way.
        property bool waits: false
        signal clicked
        width: 370
        height: 50
        radius: 25
        color: isGrey ? wideHover.hovered ? "#2effffff" : "#1dffffff" : wideHover.hovered && enabled ? "white" : "#f4f6f7"
        border.width: isGrey ? 1 : 0
        border.color: "#33ffffff"
        opacity: enabled || waits ? 1 : 0.4
        Accessible.role: Accessible.Button
        Accessible.name: text
        Accessible.onPressAction: if (enabled) clicked()
        Row {
            anchors.centerIn: parent
            spacing: 10
            visible: !wide.waits
            Image { visible: wide.isGoogle; width: 20; height: 20; sourceSize: Qt.size(60, 60); source: "qrc:/qt/qml/VelaWindow/App/icons/google.svg"; anchors.verticalCenter: parent.verticalCenter }
            Label { id: words; color: wide.isGrey ? "#f4f6f7" : "#0b0c0d"; font.pixelSize: 17; font.weight: Font.DemiBold }
        }
        PageIcon {
            name: "wait"
            size: 20
            colour: wide.isGrey ? "#f4f6f7" : "#0b0c0d"
            anchors.centerIn: parent
            visible: wide.waits
            RotationAnimator on rotation { running: wide.waits; from: 0; to: 360; duration: 900; loops: Animation.Infinite }
        }
        HoverHandler { id: wideHover }
        MouseArea { cursorShape: Qt.PointingHandCursor; anchors.fill: parent; onClicked: wide.clicked() }
    }
    component Link: Label {
        id: link
        signal clicked
        width: parent ? parent.width : 0
        height: 24
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
        color: Chosen.accent
        font.pixelSize: 15
        font.weight: Font.DemiBold
        opacity: linkHover.hovered ? 0.8 : 1
        Accessible.role: Accessible.Button
        Accessible.name: text
        Accessible.onPressAction: clicked()
        HoverHandler { id: linkHover }
        MouseArea { cursorShape: Qt.PointingHandCursor; x: (parent.width - width) / 2; width: link.implicitWidth + 20; height: parent.height; onClicked: link.clicked() }
    }
    component Entry: TextInput {
        id: entry
        property string hint
        x: 16
        height: 52
        verticalAlignment: TextInput.AlignVCenter
        clip: true
        selectByMouse: true
        color: "#f4f6f7"
        selectionColor: Chosen.accent
        font.family: look.text
        font.pixelSize: 17
        font.letterSpacing: echoMode === TextInput.Password ? 1 : -0.43
        font.hintingPreference: Font.PreferNoHinting
        readOnly: root.isBusy
        Accessible.role: Accessible.EditableText
        Accessible.name: hint
        cursorDelegate: Rectangle { width: 2; color: Chosen.accent; visible: entry.cursorVisible }
        HoverHandler { cursorShape: Qt.IBeamCursor }
        onTextEdited: root.clear()
        Label { height: 52; verticalAlignment: Text.AlignVCenter; visible: entry.text === "" && entry.preeditText === ""; text: entry.hint; font.pixelSize: 17; color: "#66f4f6f7" }
    }
    /// What went wrong in red, or a plain word.
    component Foot: Label {
        property string plain
        property bool isMiddle: false
        width: parent ? parent.width : 0
        visible: text !== ""
        topPadding: 10
        leftPadding: 20
        rightPadding: 20
        horizontalAlignment: isMiddle ? Text.AlignHCenter : Text.AlignLeft
        wrapMode: Text.Wrap
        textFormat: Text.StyledText
        color: "#80f4f6f7"
        font.pixelSize: 13
        lineHeightMode: Text.FixedHeight
        lineHeight: 18
        text: root.problem ? "<font color=\"#ff453a\">" + root.problem + "</font>" + (root.rest ? " " + root.rest : "") : plain
    }
    component Gap: Item { width: 370 }

    // MARK: The pages

    Column {
        visible: root.page === "welcome"
        x: (parent.width - 370) / 2
        y: 120
        width: 370
        Image { x: 67; width: 236; height: 236; sourceSize: Qt.size(708, 708); source: "qrc:/qt/qml/VelaWindow/App/icons/logo.svg" }
        Item {
            width: 370
            height: 28 + 6 + 24
            Label { y: -16; width: 370; height: 52; horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter; text: "Vela"; font.family: look.title; font.weight: Font.Bold; font.pixelSize: 44 }
            Label { y: 42; width: 370; height: 24; horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter; text: "Your music, and nothing in the way."; color: "#b3f4f6f7"; font.pixelSize: 17 }
        }
        Gap { height: 80 }
        Wide {
            text: "Continue with Google"
            isGoogle: true
            waits: root.isBusy
            enabled: !root.isBusy
            onClicked: {
                root.go("google")
                vela.account("google")
            }
        }
        Gap { height: 12 }
        Wide { text: "Continue with email"; isGrey: true; onClicked: root.go("create") }
        Foot { isMiddle: true; topPadding: 16 }
    }

    Column {
        visible: root.page === "google"
        x: (parent.width - 370) / 2
        y: 264
        width: 370
        Title { text: "Go on in your browser"; leftPadding: 0; horizontalAlignment: Text.AlignHCenter }
        Gap { height: 8 }
        Line { leftPadding: 0; horizontalAlignment: Text.AlignHCenter; text: "Google’s page has opened there.\nVela goes on by itself when you’re done." }
        Gap { height: 30 }
        Wide { text: "Open it again"; isGrey: true; onClicked: vela.account("browser") }
    }

    Column {
        readonly property bool isNew: root.page === "create"
        readonly property bool isBack: root.page === "signin"
        visible: isNew || isBack || root.page === "password"
        x: (parent.width - 370) / 2
        y: isNew ? 190 : 206
        width: 370
        Title { text: parent.isNew ? "Create your account" : parent.isBack ? "Welcome back" : "New password" }
        Gap { height: 8 }
        Line { text: parent.isNew ? "Your library is saved to it and is the same on every device you sign in on." : parent.isBack ? "Sign in and your library comes back." : "Pick a new password and you’re signed in." }
        Gap { height: 18 }
        Rectangle {
            width: 370
            height: emailRow.height + 52
            radius: 22
            color: "#12ffffff"
            border.width: 1
            border.color: "#1affffff"
            Item {
                id: emailRow
                width: parent.width
                height: root.page === "password" ? 0 : 52
                visible: height > 0
                Entry { id: email; width: parent.width - 32; hint: "Email"; inputMethodHints: Qt.ImhEmailCharactersOnly | Qt.ImhNoAutoUppercase; KeyNavigation.tab: secret; onAccepted: secret.forceActiveFocus() }
                Rectangle { y: 52; x: 1; width: parent.width - 2; height: 1; color: "#1affffff" }
            }
            Entry { id: secret; y: emailRow.height; width: parent.width - 32 - 32; hint: "Password"; echoMode: eye.shows ? TextInput.Normal : TextInput.Password; passwordCharacter: "•"; inputMethodHints: Qt.ImhSensitiveData; KeyNavigation.backtab: email; onAccepted: root.send() }
            Item {
                id: eye
                property bool shows: false
                x: parent.width - 38
                y: emailRow.height + 15
                width: 22
                height: 22
                Accessible.role: Accessible.Button
                Accessible.name: shows ? "Hide password" : "Show password"
                Accessible.onPressAction: shows = !shows
                Icon { name: "eye"; size: 22; ratio: 1.594; anchors.centerIn: parent; opacity: eye.shows || eyeHover.hovered ? 1 : 0.55 }
                HoverHandler { id: eyeHover; margin: 8 }
                MouseArea { cursorShape: Qt.PointingHandCursor; anchors.fill: parent; anchors.margins: -8; onClicked: eye.shows = !eye.shows }
            }
        }
        Foot { plain: root.page === "signin" ? "" : "At least 8 characters." }
        Gap { height: root.page === "password" ? 26 : 18 }
        Link {
            visible: root.page !== "password"
            text: parent.isBack ? "Forgot password?" : root.isTaken ? "Sign in instead" : "I already have an account"
            onClicked: {
                if (root.isBusy) return
                if (parent.isBack) vela.account("forgot", email.text)
                else root.go("signin")
            }
        }
        Gap { visible: root.page !== "password"; height: 26 }
        Wide { text: parent.isNew ? "Create account" : parent.isBack ? "Sign in" : "Save and sign in"; waits: root.isBusy; enabled: !root.isBusy && root.canSend; onClicked: root.send() }
    }

    Column {
        visible: root.page === "code"
        x: (parent.width - 370) / 2
        y: 250
        width: 370
        Title { text: "Check your email" }
        Gap { height: 8 }
        Line { text: "We sent a code to " + root.codeEmail + ".\nType it here." }
        Gap { height: 20 }
        Item {
            width: 370
            height: 60
            Repeater {
                model: 6
                Rectangle {
                    required property int index
                    readonly property bool isNext: index === Math.min(code.text.length, 5) && code.activeFocus && !root.isBusy
                    readonly property real wide: (370 - 5 * 9) / 6
                    x: index * (wide + 9)
                    width: wide
                    height: 60
                    radius: 14
                    color: "#12ffffff"
                    border.width: isNext ? 2 : 1
                    border.color: isNext ? Chosen.accent : "#1affffff"
                    Label { anchors.centerIn: parent; text: code.text[parent.index] ?? ""; font.family: look.title; font.weight: Font.DemiBold; font.pixelSize: 26; opacity: root.isBusy ? 0.5 : 1 }
                    Rectangle { anchors.centerIn: parent; width: 2; height: 26; color: Chosen.accent; visible: parent.isNext && code.text.length < 6 && code.cursorVisible }
                }
            }
            // Holds what the boxes show.
            TextInput {
                id: code
                anchors.fill: parent
                opacity: 0
                readOnly: root.isBusy
                inputMethodHints: Qt.ImhDigitsOnly
                Accessible.role: Accessible.EditableText
                Accessible.name: "Code"
                onTextEdited: {
                    root.clear()
                    // A pasted one may have spaces or words round it.
                    const digits = text.replace(/\D/g, "").slice(0, 6)
                    if (digits !== text) text = digits
                    if (digits.length === 6) vela.account("code", digits)
                }
                onCursorPositionChanged: cursorPosition = text.length
            }
        }
        Foot { isMiddle: true; topPadding: 22; font.pixelSize: 14; plain: root.wait > 0 ? "Send it again in " + Now.time(root.wait) : "" }
        Gap { height: 22; visible: again.visible }
        Link { id: again; visible: root.wait <= 0 && !root.isBusy; text: "Send it again"; onClicked: vela.account("sendAgain") }
    }

    Column {
        visible: root.page === "hello"
        x: (parent.width - 370) / 2
        y: 290
        width: 370
        Face { x: 131; width: 108; height: 108; radius: 54; color: "#1fffffff"; border.width: 1; border.color: "#2effffff"; letterSize: 44 }
        Gap { height: 24 }
        Title { leftPadding: 0; horizontalAlignment: Text.AlignHCenter; text: Mine.name ? "Hi, " + Mine.name : "Hi" }
        Gap { height: 24 }
        Rectangle {
            x: 85
            width: 200
            height: 4
            radius: 2
            visible: Mine.problem === ""
            color: "#24ffffff"
            Rectangle { width: Math.max(4, parent.width * Mine.progress); height: 4; radius: 2; color: Chosen.accent; Behavior on width { NumberAnimation { duration: 300; easing.type: Easing.OutQuad } } }
        }
        Line { visible: Mine.problem !== ""; leftPadding: 0; horizontalAlignment: Text.AlignHCenter; text: Mine.problem }
        Gap { height: 10; visible: Mine.problem !== "" }
        Link { visible: Mine.problem !== ""; text: "Try again"; onClicked: vela.account("loadAgain") }
    }
}
