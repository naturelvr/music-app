pragma Singleton
import QtQuick
import VelaWindow

/// Opens the one menu of the window (`PopMenu`).
QtObject {
    id: root
    signal asked(var items, real x, real y, bool isAbove, real width)
    property var waiting: null
    property bool waitsBelow: false

    /// `items`: { icon, ratio, text, isChecked, isRed, run }
    function menu(items, x, y, width) { asked(items, x, y, false, width) }

    /// The laptop's outputs, above the button, or below it.
    function outputs(button, shift, isBelow) {
        const at = button.mapToItem(null, 0, button.height)
        waiting = Qt.point(at.x + shift, isBelow ? at.y + 12 : at.y - 50)
        waitsBelow = isBelow ?? false
        vela.outputs()
    }
    property Connections answer: Connections {
        target: Now
        function onOutputsCame(outputs) {
            if (!root.waiting) return
            const kinds = { automatic: ["output", 1.017], laptop: ["laptop", 1.773], headphones: ["headphones", 0.96], speaker: ["speaker", 0.741] }
            root.asked(outputs.map(o => ({ icon: kinds[o.kind][0], ratio: kinds[o.kind][1], text: o.text, isChecked: o.chosen, run: () => vela.output(o.name) })),
                       root.waiting.x, root.waiting.y, !root.waitsBelow, 250)
            root.waiting = null
        }
    }
}
