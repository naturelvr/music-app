import SwiftUI

/// Test branch only: made-up lyrics with every kind of gap, ways of drawing to compare, and the song's time as
/// white and black squares, so that every picture of the video tells its time.
enum LyricsLab {
    static let env = ProcessInfo.processInfo.environment
    static let isOn = env["LYRICS"] != nil
    /// 0 as in 0.57.0, 1 no fade between the two ways of drawing, 2 one way of drawing while white, 3 both.
    static let way = Int(env["WAY"] ?? "0") ?? 0
    static let gaps = [0, 0.2, 0.8, 1.5]

    static func lyrics() -> Lyrics {
        let isWord = env["LYRICS"] == "word"
        let words = ["River", "Mountain", "Window", "Yellow", "Station", "Paper", "Garden"]
        return Lyrics(sync: isWord ? .word : .line, source: isWord ? .betterWord : .lrclibLine, lines: (0..<28).map { i in
            let start = 2 + Double(i) * 3.2, end = start + 3.2 - gaps[i % 4]
            let texts = [words[i % 7], "AV", "To", "we", "\(i + 1)"]
            let step = (end - start) / 5
            return LyricLine(text: texts.joined(separator: " "), start: start, end: end,
                             words: isWord ? texts.indices.map { LyricWord(text: texts[$0], start: start + Double($0) * step) } : [])
        })
    }

    static func say(_ s: String) { if isOn { QueueTest.log("LYR \(s)") } }
}

struct LyricsLabTime: View {
    let player: Player
    var body: some View {
        if LyricsLab.isOn {
            TimelineView(.animation) { _ in
                let ms = Int(player.shownElapsed * 1000)
                Canvas { context, _ in
                    context.fill(Path(CGRect(x: 0, y: 0, width: 340, height: 16)), with: .color(.black))
                    for bit in 0..<17 where ms >> (16 - bit) & 1 == 1 {
                        context.fill(Path(CGRect(x: bit * 20, y: 0, width: 20, height: 16)), with: .color(.white))
                    }
                }
                .frame(width: 340, height: 16)
            }
            .offset(x: 25, y: 64)
            .allowsHitTesting(false)
        }
    }
}
