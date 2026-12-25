pragma Singleton
import QtQuick

/// The song that plays and everything about it, as Swift last told it.
Item {
    id: root
    property string song: ""
    property string title: ""
    property string artist: ""
    property list<string> covers
    /// The song whose big cover and colours are there.
    property string cover: ""
    property bool isPlaying: false
    property bool isLoading: false
    property string problem: ""
    readonly property bool hasSong: song !== ""

    property color highlight: "#f4f6f7"
    property color ink: "#121416"
    Behavior on highlight { ColorAnimation { duration: 350 } }
    Behavior on ink { ColorAnimation { duration: 350 } }

    property bool isShuffled: false
    property string repeats: "off"
    property real volume: 1
    property bool isMuted: false
    readonly property ListModel queue: ListModel {}
    property var lyrics: ({ status: "none" })
    /// The output that is chosen.
    property string output: "Automatic"

    // MARK: The clock

    property real length: 0
    /// Seconds, as last told by the player, and when that was.
    property real toldPosition: 0
    property double toldAt: 0
    property bool runs: false
    /// Ten times a second: a tenth of a pixel a step on the line.
    property real position: 0
    readonly property real live: length > 0 ? Math.min(1, Math.max(0, position / length)) : 0
    /// On the line. At a song change it glides to its new place (`ProgressGlide`).
    readonly property real fraction: glide.from + (live - glide.from) * glide.k

    /// This very moment.
    function place() { return Math.min(length, toldPosition + (runs ? (Date.now() - toldAt) / 1000 : 0)) }
    function tell(position, songLength, isRunning) {
        toldPosition = position
        toldAt = Date.now()
        length = songLength
        runs = isRunning
        root.position = place()
    }
    /// So many seconds on, or back.
    function jump(seconds) { if (length > 0) seek(Math.min(length, Math.max(0, place() + seconds))) }
    function seek(seconds) {
        tell(seconds, length, runs)
        vela.seek(seconds)
    }
    function toggle() {
        if (!hasSong) return
        if (problem) vela.retry()
        else vela.toggle()
    }
    function time(t) {
        const whole = Math.max(0, Math.floor(t))
        return Math.floor(whole / 60) + ":" + String(whole % 60).padStart(2, "0")
    }

    Timer {
        interval: 100
        repeat: true
        running: root.runs
        onTriggered: root.position = root.place()
    }
    QtObject { id: glide; property real from: 0; property real k: 1 }
    NumberAnimation {
        id: glideTime
        target: glide
        property: "k"
        from: 0
        to: 1
        duration: 450
        easing.type: Easing.BezierSpline
        easing.bezierCurve: [1 / 3, 0, 2 / 3, 1, 1, 1]
    }

    // MARK: Messages

    signal outputsCame(var outputs)

    /// Changes only the rows that differ, so the list keeps its place and the rest can move.
    function showQueue(songs) {
        for (let i = 0; i < songs.length; i++) {
            if (i < queue.count && queue.get(i).entry === songs[i].entry) continue
            let from = -1
            for (let j = i + 1; j < queue.count; j++) if (queue.get(j).entry === songs[i].entry) { from = j; break }
            const s = songs[i]
            if (from < 0) queue.insert(i, { entry: s.entry, title: s.title, artist: s.artist, cover: s.covers[0] ?? "", spare: s.covers[1] ?? "" })
            else if (!songs.some(z => z.entry === queue.get(i).entry)) { queue.remove(i, 1); i -= 1 }
            else queue.move(from, i, 1)
        }
        if (queue.count > songs.length) queue.remove(songs.length, queue.count - songs.length)
    }

    Connections {
        target: vela
        function onMessage(m) {
            switch (m.type) {
            case "song":
                glide.from = root.fraction
                glideTime.restart()
                root.song = m.id
                if (root.lyrics.id !== m.id) root.lyrics = { id: m.id, status: "loading" }
                root.title = m.title
                root.artist = m.artist
                root.covers = m.covers
                break
            case "state":
                root.isPlaying = m.playing
                root.isLoading = m.loading
                root.problem = m.problem
                break
            case "clock":
                root.tell(m.position, m.length, m.runs)
                break
            case "cover":
                root.cover = m.id
                root.highlight = m.id ? Qt.hsva(...m.colour, 1) : "#f4f6f7"
                root.ink = m.id ? Qt.hsva(...m.ink, 1) : "#121416"
                break
            case "queue":
                root.showQueue(m.songs)
                break
            case "modes":
                root.isShuffled = m.shuffle
                root.repeats = m.repeat
                break
            case "volume":
                root.volume = m.level
                root.isMuted = m.muted
                break
            case "lyrics":
                root.lyrics = m
                break
            case "outputs":
                root.output = m.outputs.find(o => o.chosen)?.text ?? root.output
                root.outputsCame(m.outputs)
                break
            }
        }
    }
}
