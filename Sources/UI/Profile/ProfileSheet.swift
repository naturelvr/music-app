import SwiftUI

/// Settings > the own name and photo (0.53.0, `build/mock53`): a card in the place of a playlist's Name &
/// details. An empty name is allowed: playlists then say only "Playlist".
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
            CardPill(text: EditStrings.cancel, width: 75, colour: MyPlaylistValues.Colours.text, action: onClose)
                .offset(x: 15, y: 30)
            Text(ProfileStrings.title)
                .font(.system(size: 17, weight: .bold))
                .frame(width: 185, height: 36)
                .offset(x: 100, y: 34)
                .accessibilityAddTraits(.isHeader)
            CardPill(text: EditStrings.save, width: 62, colour: AppAccent.color.opacity(canSave ? 1 : 0.45), action: save)
                .disabled(!canSave)
                .offset(x: 308, y: 30)

            ProfilePhotoButton(draft: $draft, data: $data, typed: name)
                .offset(x: 15, y: 92)

            TextField(ProfileStrings.name, text: $name)
                .font(.system(size: 17))
                .textFieldStyle(.plain)
                .textInputAutocapitalization(.words)
                .autocorrectionDisabled()
                .focused($isTyping)
                .submitLabel(.done)
                .padding(.horizontal, 12)
                .frame(width: 228, height: 40)
                .background(Color.white.opacity(0.12), in: .rect(cornerRadius: 12))
                .offset(x: 142, y: hasPhoto ? 107 : 126)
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
                        .padding(.horizontal, 12)
                        .frame(height: 34)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .offset(x: 142, y: 150)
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

/// Cancel and Save: a pill on the card's glass (glass on glass would stay flat).
private struct CardPill: View {
    let text: String
    let width: CGFloat
    let colour: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(text)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(colour)
                .frame(width: width, height: 44)
                .background(.white.opacity(0.12), in: .capsule)
                .overlay { Capsule().strokeBorder(.white.opacity(0.14), lineWidth: 0.7) }
                .contentShape(.capsule)
        }
        .buttonStyle(PressScaleStyle())
    }
}
