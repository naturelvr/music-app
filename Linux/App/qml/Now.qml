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
    /// The other device that plays, or "". Its kind: phone, laptop.
    property string device: ""
    property string deviceKind: ""
    readonly property bool isAway: device !== ""

    /// The sleep timer: its minutes, -1 for the end of the track, 0 for off; and when it ends.
    property int sleep: 0
    property double sleepsAt: 0
    readonly property string sleepText: sleep > 0 ? "until " + Qt.formatTime(new Date(sleepsAt), Qt.locale().timeFormat(Locale.ShortFormat).replace(":ss", "")) : sleep < 0 ? "end of track" : ""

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

    signal outputsCame(var outputs, var devices)

    /// Changes only the rows that differ, so the list keeps its place and the rest can move.
    /// What is the same at the start and at the end stays untouched; a long stretch in between is replaced at once.
    function showQueue(songs) {
        const row = s => ({ entry: s.entry, title: s.title, artist: s.artist, cover: s.covers[0] ?? "", spare: s.covers[1] ?? "" })
        const old = []
        for (let i = 0; i < queue.count; i++) old.push(queue.get(i).entry)
        let start = 0, end = 0
        while (start < old.length && start < songs.length && old[start] === songs[start].entry) start += 1
        while (end < old.length - start && end < songs.length - start && old[old.length - 1 - end] === songs[songs.length - 1 - end].entry) end += 1
        const middle = songs.slice(start, songs.length - end), was = old.slice(start, old.length - end)
        const stays = new Set(middle.map(s => s.entry)), here = new Set(was)
        // Songs that only left, only came, or a short stretch that changed places.
        if (middle.length === 0) { if (was.length) queue.remove(start, was.length); return }
        if (was.length === 0) { queue.insert(start, middle.map(row)); return }
        // One song that moved keeps every other row where it is.
        const n = was.length
        if (n === middle.length && was.every((e, i) => e === middle[(i + n - 1) % n].entry)) return queue.move(start, start + n - 1, 1)
        if (n === middle.length && was.every((e, i) => e === middle[(i + 1) % n].entry)) return queue.move(start + n - 1, start, 1)
        if (Math.max(was.length, middle.length) > 60) {
            queue.remove(start, was.length)
            queue.insert(start, middle.map(row))
            return
        }
        for (let i = was.length - 1; i >= 0; i--) if (!stays.has(was[i])) queue.remove(start + i, 1)
        for (let i = 0; i < middle.length; i++) {
            const at = start + i
            if (!here.has(middle[i].entry)) { queue.insert(at, row(middle[i])); continue }
            let from = at
            while (queue.get(from).entry !== middle[i].entry) from += 1
            if (from !== at) queue.move(from, at, 1)
        }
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
            case "sleep":
                root.sleepsAt = m.ends
                root.sleep = m.choice
                break
            case "volume":
                root.volume = m.level
                root.isMuted = m.muted
                break
            case "lyrics":
                root.lyrics = m
                break
            case "outputs":
                root.output = m.output || root.output
                root.outputsCame(m.outputs, m.devices)
                break
            case "device":
                root.device = m.name
                root.deviceKind = m.kind
                break
            }
        }
    }
}
