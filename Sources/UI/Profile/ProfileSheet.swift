import SwiftUI

/// Settings > the own name and photo (0.53.0): a card like a playlist's Name & details. An empty name is
/// allowed: playlists then say only "Playlist".
struct ProfileSheet: View {
    let metrics: Metrics
    let onClose: () -> Void

    static let height: CGFloat = 216
    static let restTop: CGFloat = 651.6

    @State private var name = Profile.shared.name ?? ""
    @State private var draft = ProfilePicture.Draft.saved
    @State private var data: Data?
    @FocusState private var isTyping: Bool

    private typealias M = MyPlaylistValues.SongMenu

    private var hasPhoto: Bool {
        switch draft {
        case .saved: Profile.shared.photoURL != nil
        case .removed: false
        case .picked: true
        }
    }

    private var canSave: Bool {
        ProfileRules.cleaned(name) != Profile.shared.name || data != nil || (draft == .removed && Profile.shared.photoURL != nil)
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.white.opacity(0.35)
                .frame(width: M.grabberWidth, height: M.grabberHeight)
                .clipShape(.rect(cornerRadius: 2))
                .offset(x: M.grabberX, y: M.grabberTop)
                .accessibilityHidden(true)
            CardTextButton(text: EditStrings.cancel, colour: MyPlaylistValues.Colours.text, action: onClose)
                .offset(x: 15, y: 30)
            Text(ProfileStrings.title)
                .font(.system(size: 17, weight: .bold))
                .frame(width: 185, height: 22)
                .offset(x: 100, y: 34)
                .accessibilityAddTraits(.isHeader)
            CardTextButton(text: EditStrings.save, colour: AppAccent.color.opacity(canSave ? 1 : 0.45), action: save)
                .disabled(!canSave)
                .frame(width: M.width - 15, alignment: .trailing)
                .offset(y: 30)

            ProfilePhotoButton(draft: $draft, data: $data, typed: name)
                .offset(x: 15, y: 84)

            TextField(ProfileStrings.name, text: $name)
                .font(.system(size: 17))
                .textFieldStyle(.plain)
                .textInputAutocapitalization(.words)
                .autocorrectionDisabled()
                .focused($isTyping)
                .submitLabel(.done)
                .padding(.horizontal, 8)
                .frame(width: 232, height: 30)
                .background(Color.white.opacity(0.12), in: .rect(cornerRadius: 4))
                .offset(x: 138, y: hasPhoto ? 107 : 123)
                .onChange(of: name) { _, new in
                    if new.count > ProfileRules.maxNameLength { name = String(new.prefix(ProfileRules.maxNameLength)) }
                }
            if hasPhoto {
                Button {
                    data = nil
                    draft = .removed
                } label: {
                    Text(ProfileStrings.removePhoto)
                        .font(.system(size: 15))
                        .foregroundStyle(SettingsValues.Colours.destructive)
                        .padding(.horizontal, 8)
                        .frame(height: 34)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .offset(x: 138, y: 142)
            }
        }
        .frame(width: M.width, height: Self.height, alignment: .topLeading)
        .clipShape(.rect(cornerRadius: M.radius))
        .glassEffect(.regular.tint(M.glassTint), in: .rect(cornerRadius: M.radius))
        .foregroundStyle(MyPlaylistValues.Colours.text)
    }

    private func save() {
        guard canSave else { return }
        let photo: Profile.PhotoChange = if let data { .new(data) } else { draft == .removed ? .remove : .keep }
        Profile.shared.update(name: name, photo: photo)
        metrics.recordQueueEvent("Profile: saved\(data != nil ? ", new photo" : "")")
        isTyping = false
        onClose()
    }
}

/// Cancel and Save on a card.
struct CardTextButton: View {
    let text: String
    let colour: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(text)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(colour)
                .padding(.horizontal, 9)
                .frame(height: 30)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}
