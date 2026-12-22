import Foundation

/// Importing a backup (0.27.0) only adds: nothing on the phone is removed or replaced, and
/// importing the same file twice changes nothing the second time. Pure; tested on Ubuntu.
enum BackupMerge {
    /// `mine` in its own order, then the backup's items that are missing. An item in both goes
    /// through `combine(mine, backup)`. Returns how many were added.
    static func merged<T>(_ mine: [T], with backup: [T], key: (T) -> String,
                          combine: (T, T) -> T = { mine, _ in mine }) -> (list: [T], added: Int) {
        var list = mine
        var places: [String: Int] = [:]
        for (i, item) in mine.enumerated() where places[key(item)] == nil {
            places[key(item)] = i
        }
        var added = 0
        for item in backup {
            if let place = places[key(item)] {
                list[place] = combine(list[place], item)
            } else {
                places[key(item)] = list.count
                list.append(item)
                added += 1
            }
        }
        return (list, added)
    }

    /// The play log: the backup's lines that this phone doesn't have, in their order.
    static func missingLines(in mine: String, from backup: String) -> [String] {
        var seen = Set(mine.split(separator: "\n"))
        return backup.split(separator: "\n").filter { seen.insert($0).inserted }.map(String.init)
    }
}
