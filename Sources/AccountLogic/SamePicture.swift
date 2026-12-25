/// Whether two pictures show the same (0.56.0). Both are given very small, as their colours: one of them was
/// saved again as a JPEG, so the bytes of the files differ.
enum SamePicture {
    /// Points on a side.
    static let side = 16

    static func isSame(_ one: [UInt8], _ other: [UInt8]) -> Bool {
        guard one.count == other.count, !one.isEmpty else { return false }
        var sum = 0
        for (a, b) in zip(one, other) {
            let difference = abs(Int(a) - Int(b))
            if difference > 24 { return false }
            sum += difference
        }
        return sum <= one.count * 3
    }
}
