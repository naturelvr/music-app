import SwiftUI
import UIKit

/// Test branch only: which paste buttons iOS draws, and which of them react.
@MainActor
enum PasteLab {
    private final class Target: UIView {
        let name: String
        let control: UIPasteControl
        init(_ name: String, _ look: UIPasteControl.Configuration, size: CGSize?) {
            self.name = name
            control = UIPasteControl(configuration: look)
            super.init(frame: .zero)
            let accepted = UIPasteConfiguration(forAccepting: NSURL.self)
            accepted.addTypeIdentifiers(forAccepting: NSString.self)
            pasteConfiguration = accepted
            control.target = self
            addSubview(control)
            let own = control.intrinsicContentSize, fits = control.sizeThatFits(CGSize(width: 200, height: 60))
            let used = size ?? CGSize(width: max(own.width, fits.width), height: max(own.height, fits.height))
            QueueTest.log("LAB \(name): wants \(own), fits \(fits), gets \(used)")
            control.frame = CGRect(origin: .zero, size: used)
            frame.size = used
        }
        required init?(coder: NSCoder) { nil }
        override func paste(itemProviders: [NSItemProvider]) { QueueTest.log("LAB \(name): PASTED \(itemProviders.count)") }
    }

    static func show() {
        guard let window = (UIApplication.shared.connectedScenes.first as? UIWindowScene)?.windows.first else { return QueueTest.log("LAB no window") }
        let page = UIView(frame: window.bounds)
        page.backgroundColor = UIColor(white: 0.07, alpha: 1)
        func mine() -> UIPasteControl.Configuration {
            let look = UIPasteControl.Configuration()
            look.displayMode = .labelOnly; look.cornerStyle = .capsule
            look.baseBackgroundColor = ImportValues.Colours.paste; look.baseForegroundColor = ImportValues.Colours.pasteText
            return look
        }
        let plain = UIPasteControl.Configuration(); plain.displayMode = .labelOnly
        let all: [UIView] = [
            Target("80x32", mine(), size: CGSize(width: 80, height: 32)), Target("own size", mine(), size: nil),
            Target("100x44", mine(), size: CGSize(width: 100, height: 44)), Target("iOS colours", plain, size: nil),
            Target("iOS default", UIPasteControl.Configuration(), size: nil),
        ]
        for (i, view) in all.enumerated() { view.frame.origin = CGPoint(x: 40, y: 120 + i * 80); page.addSubview(view) }
        let button = UIHostingController(rootView: PasteButton(payloadType: String.self) { QueueTest.log("LAB SwiftUI: PASTED \($0.count)") }
            .labelStyle(.titleOnly).buttonBorderShape(.capsule).tint(Color(white: 0.2)))
        button.view.backgroundColor = .clear
        button.view.frame = CGRect(x: 40, y: 520, width: 200, height: 60)
        window.rootViewController?.addChild(button)
        page.addSubview(button.view)
        window.addSubview(page)
        QueueTest.log("LAB shown, the pasteboard has text: \(UIPasteboard.general.hasStrings)")
    }
}
