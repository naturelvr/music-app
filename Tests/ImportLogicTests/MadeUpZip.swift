import Foundation

/// Packs made-up files into a zip without compressing them, as a test's stand-in for the services' files.
enum MadeUpZip {
    static func make(_ files: [(name: String, data: Data)], isLarge: Bool = false, flags: Int = 0) -> Data {
        var zip = Data(), list = Data()
        for file in files {
            let place = zip.count
            let name = Data(file.name.utf8)
            zip += number(0x0403_4B50, 4) + number(20, 2) + number(flags, 2) + number(0, 2) + number(0, 4) + number(0, 4)
            zip += number(file.data.count, 4) + number(file.data.count, 4) + number(name.count, 2) + number(3, 2) + name + Data([1, 2, 3])
            zip += file.data
            // Zip64: the real numbers stand in an extra field.
            let extra = isLarge ? number(9, 2) + number(2, 2) + number(0, 2) + number(1, 2) + number(24, 2)
                + number(file.data.count, 8) + number(file.data.count, 8) + number(place, 8) : Data()
            let none = 0xFFFF_FFFF
            list += number(0x0201_4B50, 4) + number(20, 2) + number(20, 2) + number(flags, 2) + number(0, 2) + number(0, 4) + number(0, 4)
            list += number(isLarge ? none : file.data.count, 4) + number(isLarge ? none : file.data.count, 4)
            list += number(name.count, 2) + number(extra.count, 2) + number(0, 2) + number(0, 2) + number(0, 2) + number(0, 4)
            list += number(isLarge ? none : place, 4) + name + extra
        }
        let start = zip.count
        zip += list
        if isLarge {
            let end = zip.count
            zip += number(0x0606_4B50, 4) + number(44, 8) + number(45, 2) + number(45, 2) + number(0, 4) + number(0, 4)
            zip += number(files.count, 8) + number(files.count, 8) + number(list.count, 8) + number(start, 8)
            zip += number(0x0706_4B50, 4) + number(0, 4) + number(end, 8) + number(1, 4)
        }
        zip += number(0x0605_4B50, 4) + number(0, 4)
        zip += number(isLarge ? 0xFFFF : files.count, 2) + number(isLarge ? 0xFFFF : files.count, 2)
        zip += number(list.count, 4) + number(isLarge ? 0xFFFF_FFFF : start, 4) + number(5, 2) + Data("hello".utf8)
        return zip
    }

    private static func number(_ value: Int, _ size: Int) -> Data {
        Data((0..<size).map { UInt8((value >> (8 * $0)) & 0xFF) })
    }
}
