import Foundation

/// The own name and photo (0.53.0). English only.
enum ProfileStrings {
    static let edit = String(localized: "profile.edit", defaultValue: "Edit profile")
    /// Settings, while there is no name.
    static let addName = String(localized: "profile.addName", defaultValue: "Add your name")
    static let addNameSub = String(localized: "profile.addNameSub", defaultValue: "It’s shown on your playlists")
    static let title = String(localized: "profile.title", defaultValue: "Your profile")
    static let name = String(localized: "profile.name", defaultValue: "Your name")
    static let removePhoto = String(localized: "profile.removePhoto", defaultValue: "Remove photo")
    /// VoiceOver.
    static let changePhoto = String(localized: "profile.changePhoto", defaultValue: "Change photo")
}
