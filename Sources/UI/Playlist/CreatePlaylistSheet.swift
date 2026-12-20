import SwiftUI
import UIKit

/// "Give your playlist a name" (Flow 1; boards CreatePlaylist, CreatePlaylistTyping). Shown in a
/// `DragSheet` (full width from y 62, black above it; pull down or tap the black to close).
/// The field is focused on open with the keyboard up. The suggested name "My playlist #N" is a
/// grey placeholder with the caret at its left edge; typing replaces it. Create (button or the
/// keyboard's return key) makes the playlist; an empty field uses the suggestion. X closes
/// without creating.
struct CreatePlaylistSheet: View {
    let suggestion: String
    let onCreate: (String) -> Void
    let onClose: () -> Void

    @State private var text = ""
    @State private var created = false

    private typealias V = MyPlaylistValues.Create
    private typealias C = MyPlaylistValues.Colours

    var body: some View {
        ZStack(alignment: .topLeading) {
            LinearGradient(stops: V.stops, startPoint: .top, endPoint: .bottom)

            Button(action: onClose) {
                CloseCross()
                    .stroke(C.text, style: StrokeStyle(lineWidth: V.closeStroke, lineCap: .round, lineJoin: .round))
                    .frame(width: V.closeSize, height: V.closeSize)
                    .frame(width: 44, height: 44)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(MyPlaylistStrings.close)
            // 44 touch area centred on the 24 box.
            .offset(x: V.closeX - 10, y: V.closeTop - 10)

            Text(MyPlaylistStrings.createTitle)
                .font(.system(size: V.titleSize, weight: .bold))
                .foregroundStyle(C.text)
                .lineLimit(1)
                .frame(width: HomeValues.canvasWidth, height: V.titleLineHeight)
                .offset(y: V.titleTop)
                .accessibilityAddTraits(.isHeader)

            NameField(text: $text, placeholder: suggestion, onReturn: create)
                .frame(width: V.fieldWidth, height: V.fieldLineHeight)
                .offset(x: V.fieldX, y: V.fieldTop)

            V.underline
                .frame(width: V.fieldWidth, height: V.underlineHeight)
                .offset(x: V.fieldX, y: V.underlineTop)
                .accessibilityHidden(true)

            Button(action: create) {
                Text(MyPlaylistStrings.create)
                    .font(.system(size: V.createTextSize, weight: .bold))
                    .foregroundStyle(V.createInk)
                    .frame(width: V.createWidth, height: V.createHeight)
                    .background(AppAccent.color, in: .rect(cornerRadius: V.createRadius))
                    .contentShape(.rect(cornerRadius: V.createRadius))
            }
            .buttonStyle(.plain)
            .offset(x: V.createX, y: V.createTop)
        }
        .frame(width: HomeValues.canvasWidth, height: V.sheetHeight, alignment: .topLeading)
        .clipShape(UnevenRoundedRectangle(topLeadingRadius: V.radius, topTrailingRadius: V.radius))
        .ignoresSafeArea()
        .ignoresSafeArea(.keyboard)
    }

    private func create() {
        guard !created else { return }
        created = true
        onCreate(text)
    }

    /// X: M5 5l14 14 M19 5L5 19 in a 24 box.
    private struct CloseCross: Shape {
        func path(in rect: CGRect) -> Path {
            let s = rect.width / 24
            func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * s, y: rect.minY + y * s) }
            var p = Path()
            p.move(to: pt(5, 5)); p.addLine(to: pt(19, 19))
            p.move(to: pt(19, 5)); p.addLine(to: pt(5, 19))
            return p
        }
    }
}

/// The name field: a UIKit text field, so the caret can be the board's 3 x 40 bar in the accent
/// and sit at the placeholder's left edge while the field is empty. Native for everything else
/// (capitalised first letter, the system keyboard with its check-style return key, which iOS
/// greys out while the field is empty).
private struct NameField: UIViewRepresentable {
    @Binding var text: String
    let placeholder: String
    let onReturn: () -> Void

    private typealias V = MyPlaylistValues.Create

    func makeUIView(context: Context) -> CaretField {
        let field = CaretField()
        field.delegate = context.coordinator
        field.font = .systemFont(ofSize: V.fieldSize, weight: .bold)
        field.textColor = .white
        field.textAlignment = .center
        field.tintColor = AppAccent.uiColor
        field.autocapitalizationType = .sentences
        field.autocorrectionType = .default
        field.returnKeyType = .done
        field.enablesReturnKeyAutomatically = true
        field.keyboardAppearance = .dark
        field.borderStyle = .none
        field.backgroundColor = .clear
        field.attributedPlaceholder = NSAttributedString(
            string: placeholder,
            attributes: [.foregroundColor: UIColor(V.placeholder),
                         .font: UIFont.systemFont(ofSize: V.fieldSize, weight: .bold)])
        field.addTarget(context.coordinator, action: #selector(Coordinator.changed(_:)), for: .editingChanged)
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        // Focus once the field is in the window (keyboard up on open).
        field.focusWhenShown = true
        return field
    }

    func updateUIView(_ field: CaretField, context: Context) {
        context.coordinator.parent = self
        if field.text != text { field.text = text }
        field.tintColor = AppAccent.uiColor
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    @MainActor
    final class Coordinator: NSObject, UITextFieldDelegate {
        var parent: NameField
        init(_ parent: NameField) { self.parent = parent }

        @objc func changed(_ field: UITextField) {
            parent.text = field.text ?? ""
            field.setNeedsLayout()
        }

        func textFieldShouldReturn(_ field: UITextField) -> Bool {
            parent.onReturn()
            return false
        }
    }
}

/// Caret 3 x 40 (2 below the field's top). Empty: at the left edge of the centred placeholder.
final class CaretField: UITextField {
    private typealias V = MyPlaylistValues.Create

    /// Become first responder the first time the field is in a window.
    var focusWhenShown = false

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard focusWhenShown, window != nil else { return }
        focusWhenShown = false
        DispatchQueue.main.async { [weak self] in _ = self?.becomeFirstResponder() }
    }

    override func caretRect(for position: UITextPosition) -> CGRect {
        var rect = super.caretRect(for: position)
        if (text ?? "").isEmpty, let placeholder = attributedPlaceholder {
            let width = ceil(placeholder.size().width)
            rect.origin.x = max((bounds.width - width) / 2, 0)
        }
        rect.origin.y = V.caretTopInField
        rect.size = CGSize(width: V.caretWidth, height: V.caretHeight)
        return rect
    }
}

/// 0.20.0: the picker's "New playlist": the Create sheet (as from Library), then the song(s) go
/// into the new playlist; the page in front stays (no jump to Library).
struct NewPlaylistForSongsSheet: View {
    let songs: [Song]
    let source: String
    let playlists: Playlists
    let metrics: Metrics
    let sheets: PlaylistSheets
    private typealias C = MyPlaylistValues.Create

    var body: some View {
        DragSheet(
            name: "Create playlist (picker)",
            frame: CGRect(x: 0, y: C.sheetTop, width: HomeValues.canvasWidth, height: C.sheetHeight),
            scrim: 1,
            closeRequest: sheets.closeRequest,
            excluded: { _ in false },
            onClosed: { sheets.closed() },
            content: AnyView(CreatePlaylistSheet(
                suggestion: playlists.suggestedName,
                onCreate: { typed in
                    let playlist = playlists.create(named: typed)
                    let added = playlists.addAll(songs, to: playlist.id)
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    metrics.recordQueueEvent("Playlist created: \(playlist.name) with \(added) song(s) (picker, \(source))")
                    sheets.requestClose()
                },
                onClose: { sheets.requestClose() })))
    }
}

