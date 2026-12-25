pragma Singleton
import QtQuick

/// The person who is signed in, and their library. It is only shown here: changes are made on the iPhone until syncing.
Item {
    id: root
    /// This build knows Vela's server.
    property bool isOffered: false
    property bool isIn: false
    /// What lies over the window: "" until it is known, "none", "welcome", or "greeting" while the library comes in.
    property string cover: ""
    property real progress: 0
    property string problem: ""
    property string email: ""
    property bool hasGoogle: false
    property string name: ""
    property string letter: ""
    property list<string> photo

    /// Liked Songs aside: { kind, id, title, line, added, covers, grid }
    property var items: []
    property var likes: ({})
    property int likeCount: 0
    /// { recent, mixes, onRepeat, start, releases, isMaking, problem }
    property var home: null

    signal formCame(var form)
    signal libraryCame

    Connections {
        target: vela
        function onMessage(m) {
            switch (m.type) {
            case "account":
                root.progress = m.progress
                root.problem = m.problem
                root.email = m.email
                root.hasGoogle = m.hasGoogle
                root.name = m.name
                root.letter = m.letter
                if (root.photo[0] !== m.photo[0]) root.photo = m.photo
                root.isOffered = m.isOffered
                root.isIn = m.isIn
                root.cover = m.cover
                break
            case "form":
                root.formCame(m)
                break
            case "library": {
                const likes = {}
                for (const id of m.likes) likes[id] = true
                root.likes = likes
                root.likeCount = m.likes.length
                root.items = m.items
                root.libraryCame()
                break
            }
            case "home":
                root.home = m
                break
            case "browse":
                Qt.openUrlExternally(m.url)
                break
            }
        }
    }
}
