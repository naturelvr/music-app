import SwiftUI

private typealias S = SettingsValues
private typealias C = SettingsValues.Colours

/// "App icon" in Settings > Appearance (0.28.0): the two icons in a row, a ring on the active one.
struct AppIconPicker: View {
    private var icon: AppIcon { .shared }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingsGroupLabel(text: SettingsStrings.appIcon)
            SettingsGroup {
                HStack(spacing: S.IconPicker.gap) {
                    ForEach(AppIcon.Choice.allCases, id: \.self) { choice in
                        button(choice)
                    }
                }
                .padding(.vertical, S.IconPicker.vertical)
                .padding(.horizontal, S.IconPicker.horizontal)
            }
        }
        .onAppear { icon.refresh() }
    }

    private func button(_ choice: AppIcon.Choice) -> some View {
        let selected = icon.current == choice
        return Button { icon.select(choice) } label: {
            Image(choice.preview)
                .resizable()
                .frame(width: S.IconPicker.size, height: S.IconPicker.size)
                .clipShape(.rect(cornerRadius: S.IconPicker.radius))
                .overlay {
                    if selected {
                        RoundedRectangle(cornerRadius: S.IconPicker.radius + S.Swatch.ringOutside)
                            .strokeBorder(C.text, lineWidth: S.Swatch.ring)
                            .padding(-S.Swatch.ringOutside)
                    }
                }
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(choice.name)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private extension AppIcon.Choice {
    /// The picker's picture (an app icon set can't be shown in a view).
    var preview: String {
        switch self {
        case .blueRibbon: "app-icon-blue"
        case .audioRibbon: "app-icon-audio"
        }
    }

    var name: String {
        switch self {
        case .blueRibbon: SettingsStrings.appIconBlue
        case .audioRibbon: SettingsStrings.appIconAudio
        }
    }
}
