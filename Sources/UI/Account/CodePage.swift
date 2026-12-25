import SwiftUI
import UIKit

/// "Check your email": six digits, and it goes on by itself (0.54.0).
struct CodePage: View {
    let forms: AccountForms
    /// The code was right and there is more to do on another page.
    let onNext: () -> Void
    /// The new address counts.
    let onDone: () -> Void
    let onBack: () -> Void

    @State private var code = ""

    var body: some View {
        ZStack(alignment: .topLeading) {
            HomeBackground()
            FirstStartTitle(title: AccountStrings.codeTitle, line: AccountStrings.codeLine(forms.codeEmail), lines: 2)
                .offset(y: 122)
            boxes
                .offset(x: 20, y: 226)
            under
                .frame(width: HomeValues.canvasWidth)
                .offset(y: 304)
            PageBackButton {
                Keyboard.close()
                onBack()
            }
        }
        .firstStartPage()
        .onAppear { forms.clearProblem() }
        .onChange(of: code) { _, new in
            guard !new.isEmpty else { return }
            forms.clearProblem()
            if new.count == AccountRules.codeLength { check(new) }
        }
    }

    private var boxes: some View {
        ZStack(alignment: .topLeading) {
            ForEach(0 ..< AccountRules.codeLength, id: \.self) { place in
                box(place)
                    .offset(x: 61.6 * CGFloat(place))
            }
            .accessibilityHidden(true)
            // Over the boxes, so that a held finger offers Paste.
            CodeField(code: $code)
                .frame(width: 362, height: 60)
        }
        .opacity(forms.busy == .code && code.count == AccountRules.codeLength ? 0.5 : 1)
    }

    private func box(_ place: Int) -> some View {
        let digits = Array(code), isNext = place == digits.count
        return RoundedRectangle(cornerRadius: 14)
            .fill(.white.opacity(0.08))
            .strokeBorder(isNext ? AppAccent.color : .white.opacity(0.1), lineWidth: isNext ? 2 : 1)
            .overlay {
                if place < digits.count {
                    Text(String(digits[place]))
                        .font(.system(size: 26, weight: .semibold))
                } else if isNext {
                    BlinkingCaret()
                }
            }
            .frame(width: 54, height: 60)
    }

    private var under: some View {
        VStack(spacing: 8) {
            if let problem = forms.problem.map(AccountStrings.problem) {
                Text([problem.red, problem.rest].compactMap { $0 }.joined(separator: " "))
                    .foregroundStyle(SettingsValues.Colours.destructive)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 20)
            }
            TimelineView(.periodic(from: .now, by: 1)) { moment in
                let left = AccountRules.wait(since: forms.codeSent, for: forms.codeWait, now: moment.date)
                Button { Task { await forms.sendAgain() } } label: {
                    Text(left > 0 ? AccountStrings.sendAgain(in: AccountRules.clock(left)) : AccountStrings.sendAgain)
                        .monospacedDigit()
                        .foregroundStyle(left > 0 ? HomeValues.Colours.textMain.opacity(0.55) : AppAccent.color)
                        .contentShape(Rectangle().inset(by: -12))
                }
                .buttonStyle(.plain)
                .disabled(left > 0 || forms.busy != nil)
            }
        }
        .font(.system(size: 14))
    }

    private func check(_ full: String) {
        Task {
            switch await forms.check(full) {
            case .code: onNext()
            case .done:
                Keyboard.close()
                onDone()
            case .stay:
                // Kept when only the connection failed: the last digit again tries again.
                code = forms.problem == .badCode ? "" : String(full.dropLast())
            }
        }
    }
}

private struct BlinkingCaret: View {
    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.55)) { moment in
            let isOn = Int(moment.date.timeIntervalSinceReferenceDate / 0.55) % 2 == 0
            Capsule()
                .fill(AppAccent.color)
                .frame(width: 2, height: 26)
                .opacity(isOn ? 1 : 0)
                .animation(.easeInOut(duration: 0.2), value: isOn)
        }
    }
}

/// The digits come in here; the boxes show them.
private struct CodeField: UIViewRepresentable {
    @Binding var code: String

    func makeUIView(context: Context) -> HiddenTextField {
        let field = HiddenTextField()
        field.keyboardType = .numberPad
        field.textContentType = .oneTimeCode
        field.keyboardAppearance = .dark
        field.textColor = .clear
        field.tintColor = .clear
        field.textAlignment = .center
        field.accessibilityLabel = AccountStrings.codeField
        field.addTarget(context.coordinator, action: #selector(Coordinator.changed(_:)), for: .editingChanged)
        return field
    }

    func updateUIView(_ field: HiddenTextField, context: Context) {
        context.coordinator.parent = self
        if field.text != code { field.text = code }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    @MainActor
    final class Coordinator: NSObject {
        var parent: CodeField
        init(_ parent: CodeField) { self.parent = parent }

        @objc func changed(_ field: UITextField) {
            let code = AccountRules.code(field.text ?? "")
            if field.text != code { field.text = code }
            if parent.code != code { parent.code = code }
        }
    }
}

private final class HiddenTextField: UITextField {
    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil else { return }
        DispatchQueue.main.async { [weak self] in _ = self?.becomeFirstResponder() }
    }

    override func caretRect(for position: UITextPosition) -> CGRect { .zero }
    override func selectionRects(for range: UITextRange) -> [UITextSelectionRect] { [] }
}
