import Foundation
import Observation

/// The own name and photo (0.53.0), and whether the first start is over: `profile.json` and its second
/// copy, the photo beside them.
@MainActor
@Observable
final class Profile {
    static let shared = Profile()

    private struct File: Codable {
        var name: String?
        var photoFile: String?
        var firstStart: FirstStartRules.Stage?
    }

    enum PhotoChange {
        case keep, remove
        /// JPEG.
        case new(Data)
    }

    /// nil: none given.
    private(set) var name: String?
    private(set) var photoURL: URL?
    /// The first start covers the app.
    private(set) var isFirstStart = false

    /// After every change: it is saved to the account (0.54.0).
    @ObservationIgnored var onChange: (@MainActor () -> Void)?
    @ObservationIgnored private var photoFile: String?
    @ObservationIgnored private var stage: FirstStartRules.Stage?
    @ObservationIgnored private let file = SafeFile<File>(folder: .applicationSupportDirectory, name: "profile")

    private init() {
        load()
    }

    var loadNote: String { file.note }
    var isLoaded: Bool { !file.isWaiting }
    var initial: String? { ProfileRules.initial(name) }

    /// The app came to the front: once more if the file couldn't be opened at launch.
    func loadIfWaiting() {
        if file.isWaiting { load() }
    }

    func update(name typed: String, photo: PhotoChange) {
        name = ProfileRules.cleaned(typed)
        set(photo)
        save()
        onChange?()
    }

    /// Signed out (0.54.0): the next one begins anew.
    func removeAll() {
        name = nil
        set(.remove)
        isFirstStart = true
        stage = .started
        save()
    }

    // MARK: First start

    /// `isLoaded`: every list could be read; `isEmpty`: there is nothing in them.
    func decideFirstStart(isLoaded: Bool, isEmpty: Bool) {
        switch FirstStartRules.decide(stage: stage, isLoaded: isLoaded && self.isLoaded, isEmpty: isEmpty) {
        case .wait, .pass:
            break
        case .show:
            isFirstStart = true
            stage = .started
            save()
        case .adopt:
            if name == nil { name = ProfileRules.olderName }
            stage = .done
            save()
        }
    }

    func finishFirstStart() {
        isFirstStart = false
        stage = .done
        save()
    }

    // MARK: Backup

    /// Only what isn't set on this phone.
    func addMissing(_ other: BackupProfile) {
        if name == nil { name = other.name.flatMap(ProfileRules.cleaned) }
        if photoURL == nil, let photo = other.photo { set(.new(photo)) }
        save()
        onChange?()
    }

    // MARK: Syncing (0.58.0)

    func written() async { await file.written() }

    /// From another device.
    func take(name new: String?) {
        name = new.flatMap(ProfileRules.cleaned)
        save()
    }

    /// Nil: it was removed. False: it can't be written here.
    @discardableResult
    func take(photo: Data?) -> Bool {
        let old = photoURL
        set(photo.map(PhotoChange.new) ?? .remove)
        save()
        return photo == nil ? photoURL == nil : photoURL != old
    }

    // MARK: File

    private func set(_ photo: PhotoChange) {
        let old = photoURL
        switch photo {
        case .keep:
            return
        case .remove:
            photoFile = nil
            photoURL = nil
        case let .new(data):
            // A new name each time: pictures are kept in memory by their address.
            let name = "profile-\(Int(Date().timeIntervalSince1970 * 1000)).jpg"
            let url = URL.applicationSupportDirectory.appending(path: name)
            guard (try? data.write(to: url, options: .atomic)) != nil else { return }
            photoFile = name
            photoURL = url
        }
        if let old { try? FileManager.default.removeItem(at: old) }
    }

    private func load() {
        guard let saved = file.load() else { return }
        name = saved.name
        stage = saved.firstStart
        photoFile = saved.photoFile
        photoURL = saved.photoFile.map { URL.applicationSupportDirectory.appending(path: $0) }
    }

    private func save() {
        file.save(File(name: name, photoFile: photoFile, firstStart: stage))
    }
}
