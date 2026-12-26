import SwiftUI

/// Which device plays (0.59.0): opened by the player's middle icon while Vela is open on another device. Its last row opens
/// Apple's own list, which the icon opens directly at other times.
struct DeviceMenu: View {
    let devices: Devices
    let onClose: () -> Void

    private typealias V = NowPlayingValues.DeviceMenu

    var body: some View {
        VStack(spacing: 0) {
            row(DeviceStrings.thisPhone, symbol: AppSymbol.phone, width: V.phoneWidth, isChosen: devices.shown == nil) { devices.come() }
            ForEach(listed) { device in
                row(device.name, symbol: device.symbol, width: device.kind == .phone ? V.phoneWidth : V.laptopWidth,
                    isChosen: devices.shown?.id == device.id) { devices.handOver(to: device.id) }
            }
            Rectangle()
                .fill(V.lineColour)
                .frame(height: 1)
                .padding(.vertical, V.lineMarginY)
                .padding(.horizontal, V.lineMarginX)
            DeviceRow(name: DeviceStrings.airPlay, symbol: AppSymbol.device, width: V.outputWidth, isChosen: false)
                .accessibilityHidden(true)
                // Apple's picker has no other way to be opened than a tap on it.
                .overlay { RoutePicker(onOpen: onClose).accessibilityLabel(DeviceStrings.airPlay) }
        }
        .padding(V.padding)
        .frame(width: V.width)
        .background {
            RoundedRectangle(cornerRadius: V.radius, style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay { RoundedRectangle(cornerRadius: V.radius, style: .continuous).fill(V.background) }
                .overlay { RoundedRectangle(cornerRadius: V.radius, style: .continuous).strokeBorder(V.border) }
                .shadow(color: V.shadow, radius: V.shadowRadius, y: V.shadowY)
        }
        .foregroundStyle(NowPlayingValues.Colours.textMain)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape, onClose)
    }

    /// The one that plays stays in the list while its connection is gone for a moment.
    private var listed: [OtherDevice] {
        guard let shown = devices.shown, !devices.others.contains(where: { $0.id == shown.id }) else { return devices.others }
        return devices.others + [shown]
    }

    private func row(_ name: String, symbol: String, width: CGFloat, isChosen: Bool, action: @escaping () -> Void) -> some View {
        Button {
            onClose()
            if !isChosen { action() }
        } label: {
            DeviceRow(name: name, symbol: symbol, width: width, isChosen: isChosen)
        }
        .buttonStyle(DeviceRowStyle())
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}

private struct DeviceRow: View {
    let name: String
    let symbol: String
    let width: CGFloat
    let isChosen: Bool

    private typealias V = NowPlayingValues.DeviceMenu

    var body: some View {
        ZStack(alignment: .leading) {
            if isChosen {
                SymbolIcon(name: AppSymbol.check, width: V.checkWidth)
                    .offset(x: V.checkX)
            }
            SymbolIcon(name: symbol, width: width)
                .frame(width: V.iconBox)
                .offset(x: V.iconX)
            Text(name)
                .font(.system(size: V.fontSize))
                .lineLimit(1)
                .padding(.leading, V.textX)
                .padding(.trailing, V.checkX)
        }
        .frame(maxWidth: .infinity, minHeight: V.rowHeight, maxHeight: V.rowHeight, alignment: .leading)
        .contentShape(.rect)
    }
}

private struct DeviceRowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(configuration.isPressed ? NowPlayingValues.DeviceMenu.pressed : .clear,
                        in: .rect(cornerRadius: NowPlayingValues.DeviceMenu.rowRadius))
    }
}

extension OtherDevice {
    var symbol: String { kind == .phone ? AppSymbol.phone : AppSymbol.laptop }
}

enum DeviceStrings {
    static let title = String(localized: "devices.title", defaultValue: "Output device")
    static let thisPhone = String(localized: "devices.thisPhone", defaultValue: "This iPhone")
    static let airPlay = String(localized: "devices.airPlay", defaultValue: "AirPlay & Bluetooth")
    static func playsOn(_ name: String) -> String { String(localized: "devices.playsOn", defaultValue: "Plays on \(name)") }
}
