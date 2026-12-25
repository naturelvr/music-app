import PhotosUI
import SwiftUI
import UIKit

/// The own photo in a circle; without one the name's first letter, without a name a person (0.53.0).
struct ProfilePicture: View {
    enum Draft: Equatable {
        case saved
        /// Taken away or picked, but not saved yet.
        case removed
        case picked(UIImage)
    }

    let size: CGFloat
    let letterSize: CGFloat
    var letterWeight: Font.Weight = .semibold
    var draft = Draft.saved
    /// The first letter while a name is being typed; nil: of the saved name.
    var typed: String?
    var isInteractive = false

    private var letter: String? { typed.map { ProfileRules.initial($0) } ?? Profile.shared.initial }

    var body: some View {
        if case let .picked(image) = draft {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
                .frame(width: size, height: size)
                .clipShape(.circle)
        } else if draft == .saved, let url = Profile.shared.photoURL {
            CoverArt(url: url, size: size)
                .clipShape(.circle)
        } else {
            Group {
                if let letter {
                    Text(letter)
                        .font(.system(size: letterSize, weight: letterWeight))
                } else {
                    SymbolIcon(name: AppSymbol.person, width: size * 0.36)
                }
            }
            .foregroundStyle(HomeValues.Colours.textMain)
            .frame(width: size, height: size)
            .contentShape(.circle)
            .glassEffect(isInteractive ? .regular.interactive() : .regular, in: .circle)
        }
    }
}

/// The picture with a camera badge: tapping it picks a photo.
struct ProfilePhotoButton: View {
    static let size: CGFloat = 108

    @Binding var draft: ProfilePicture.Draft
    /// The picked photo's JPEG.
    @Binding var data: Data?
    let typed: String
    @State private var item: PhotosPickerItem?

    var body: some View {
        // A view of its own (main-actor, so Sendable): the picker takes its label in a Sendable closure.
        let label = ProfilePhotoLabel(draft: draft, typed: typed)
        PhotosPicker(selection: $item, matching: .images, photoLibrary: .shared()) { label }
            .buttonStyle(.plain)
            .accessibilityLabel(ProfileStrings.changePhoto)
            .onChange(of: item) { _, item in
                guard let item else { return }
                Task {
                    guard let photo = await SquarePhoto.read(item, side: 600) else { return }
                    data = photo.data
                    draft = .picked(photo.image)
                }
            }
    }
}

private struct ProfilePhotoLabel: View {
    let draft: ProfilePicture.Draft
    let typed: String

    var body: some View {
        ProfilePicture(size: ProfilePhotoButton.size, letterSize: 44, draft: draft, typed: typed)
            .overlay(alignment: .bottomTrailing) {
                CameraBadge(isOnGlass: true)
            }
            .contentShape(.circle)
    }
}

/// On a picture that can be changed (0.41.0).
struct CameraBadge: View {
    /// The own profile's: darker and with a thin ring, or it would be lost on the grey circle.
    var isOnGlass = false

    var body: some View {
        ZStack {
            Circle().fill(isOnGlass ? Color(red: 20 / 255, green: 20 / 255, blue: 22 / 255).opacity(0.72) : .black.opacity(0.45))
            if isOnGlass { Circle().strokeBorder(.white.opacity(0.18), lineWidth: 1).padding(-1) }
            SymbolIcon(name: AppSymbol.camera, width: 17)
                .foregroundStyle(.white)
        }
        .frame(width: 30, height: 30)
    }
}

/// A photo from the picker, cut to a square.
enum SquarePhoto {
    @MainActor
    static func read(_ item: PhotosPickerItem, side most: CGFloat) async -> (image: UIImage, data: Data?)? {
        guard let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) else { return nil }
        let side = min(image.size.width, image.size.height)
        let target = min(side, most)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let square = UIGraphicsImageRenderer(size: CGSize(width: target, height: target), format: format).image { _ in
            let scale = target / side
            let w = image.size.width * scale
            let h = image.size.height * scale
            image.draw(in: CGRect(x: (target - w) / 2, y: (target - h) / 2, width: w, height: h))
        }
        return (square, square.jpegData(compressionQuality: 0.85))
    }
}
