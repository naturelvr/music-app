pragma Singleton
import QtQuick

/// The person who is signed in, and their library.
Item {
    id: root
    /// This build knows Vela's server.
    property bool isOffered: false
    property bool isIn: false
    /// What lies over the window: "" until it is known, "none", "welcome", "greeting" while the library comes in, or "first" for the first start.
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
    /// False: an iPhone without syncing saves to the account, so the library is only shown.
    property bool canChange: false
    /// { "kind:id": true }: what is in the library
    property var kept: ({})
    /// The person's playlists, newest first: { id, name, about, songs }
    property var lists: []
    /// For a new playlist.
    property string newName: ""
    /// { recent, mixes, onRepeat, start, releases, isMaking, isLoading, isEmpty, problem }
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
                root.canChange = m.canChange
                root.newName = m.newName
                root.lists = m.lists
                const likes = {}, kept = {}
                for (const id of m.likes) likes[id] = true
                root.likes = likes
                root.likeCount = m.likes.length
                for (const item of m.items) kept[item.kind + ":" + item.id] = true
                root.kept = kept
                // The same again would start the pages anew.
                if (JSON.stringify(m.items) !== JSON.stringify(root.items)) root.items = m.items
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
