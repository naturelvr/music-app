import SwiftUI
import UIKit

/// "What's your name?": the name and photo, both can be skipped (0.53.0).
struct NamePage: View {
    let onNext: () -> Void
    /// nil: the first page of a new account.
    var onBack: (() -> Void)?

    @State private var name = Profile.shared.name ?? ""
    @State private var draft = ProfilePicture.Draft.saved
    @State private var data: Data?
    @State private var keyboardTop = Keyboard.top

    private var canGoOn: Bool {
        ProfileRules.cleaned(name) != nil || data != nil || Profile.shared.photoURL != nil
    }

    private var buttonTop: CGFloat {
        WideButton.top(over: keyboardTop)
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            HomeBackground()
            Text(FirstStartStrings.nameTitle)
                .font(.system(size: 26, weight: .bold))
                .tracking(-0.3)
                .frame(width: HomeValues.canvasWidth, height: 32)
                .offset(y: 122)
                .accessibilityAddTraits(.isHeader)
            ProfilePhotoButton(draft: $draft, data: $data, typed: name)
                .offset(x: 147, y: 176)
            NameField(text: $name, placeholder: ProfileStrings.name, isPersonName: true, onReturn: goOn)
                .frame(width: 322, height: 44)
                .offset(x: 40, y: 302)
                .onChange(of: name) { _, new in
                    if new.count > ProfileRules.maxNameLength { name = String(new.prefix(ProfileRules.maxNameLength)) }
                }
            Color.white.opacity(0.45)
                .frame(width: 322, height: 1.5)
                .offset(x: 40, y: 353)
                .accessibilityHidden(true)
            Text(FirstStartStrings.nameHint)
                .font(.system(size: 14))
                .lineSpacing(2)
                .multilineTextAlignment(.center)
                .foregroundStyle(HomeValues.Colours.textMain.opacity(0.6))
                .frame(width: HomeValues.canvasWidth)
                .offset(y: 367)
            WideButton(title: FirstStartStrings.next, isOn: canGoOn, action: goOn)
                .offset(y: buttonTop)
            if let onBack {
                PageBackButton {
                    Keyboard.close()
                    onBack()
                }
            }
            SkipButton {
                Keyboard.close()
                onNext()
            }
        }
        .firstStartPage()
        .followsKeyboard($keyboardTop)
    }

    private func goOn() {
        guard canGoOn else { return }
        Keyboard.close()
        Profile.shared.update(name: name, photo: data.map(Profile.PhotoChange.new) ?? .keep)
        // Saved: a second time Continue keeps the photo.
        data = nil
        draft = .saved
        onNext()
    }
}
