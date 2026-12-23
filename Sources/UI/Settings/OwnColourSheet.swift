import UIKit

/// iOS's colour sheet for an own accent colour (0.38.0). The app follows while choosing.
@MainActor
final class OwnColourSheet: NSObject, UIColorPickerViewControllerDelegate {
    static let shared = OwnColourSheet()

    func show() {
        guard let top = SharePresenter.settledTop() else { return }
        let sheet = UIColorPickerViewController()
        sheet.title = SettingsStrings.customColour
        sheet.supportsAlpha = false
        sheet.selectedColor = AppAccent.shared.ownUIColour
        sheet.delegate = self
        top.present(sheet, animated: true)
    }

    func colorPickerViewController(_ viewController: UIColorPickerViewController, didSelect color: UIColor,
                                   continuously: Bool) {
        AppAccent.shared.setOwn(color)
    }
}
