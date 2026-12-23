/// The black bars above and below a video's picture (0.39.0). Pure; tested on Ubuntu.
enum FilmBars {
    /// A row counts as black up to this brightness (of 255).
    static let black: UInt8 = 20
    /// Thinner bars aren't worth a cut; more than this in all is a dark picture, not bars.
    static let thinnest = 0.01
    static let mostInAll = 0.55

    /// Rows to cut at the top and the same number at the bottom. Film bars are equally thick, so the thinner
    /// side counts: a dark sky or floor next to a bar stays.
    /// - Parameter rows: the brightest spot of every row, top to bottom.
    static func cut(rows: [UInt8]) -> Int {
        let top = rows.prefix { $0 <= black }.count
        let bottom = rows.reversed().prefix { $0 <= black }.count
        let bar = min(top, bottom)
        let height = Double(rows.count)
        guard bar > 0, Double(bar) >= height * thinnest, Double(2 * bar) <= height * mostInAll else { return 0 }
        // The bar's edge is soft: a little more goes.
        return bar + max(2, rows.count / 360)
    }
}
