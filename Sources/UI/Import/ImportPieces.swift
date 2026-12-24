import SwiftUI
import UIKit

private typealias S = SettingsValues
private typealias C = SettingsValues.Colours
private typealias V = ImportValues

/// The white button across the page.
struct ImportPill: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: V.Pill.textSize, weight: .semibold))
                .foregroundStyle(V.Colours.pillText)
                .lineLimit(1)
                .frame(maxWidth: .infinity)
                .frame(height: V.Pill.height)
                .background(C.text, in: .capsule)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .padding(.horizontal, V.Pill.side)
    }
}

/// Small text that isn't under a group: 20 from the sides.
struct ImportFoot: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: S.Foot.size))
            .foregroundStyle(C.foot)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, V.side)
    }
}

/// A foot that first says in red what went wrong.
struct ImportProblemFoot: View {
    let problem: (what: String, help: String)

    var body: some View {
        Text("\(Text(problem.what).foregroundStyle(C.destructive)) \(problem.help)")
            .font(.system(size: S.Foot.size))
            .foregroundStyle(C.foot)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, S.Foot.side)
            .padding(.top, S.Foot.top)
    }
}

/// A row that opens a page: "Spotify", "Get your file".
struct ImportLinkRow: View {
    let title: String
    var subtitle: String?
    var value: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: S.Group.gap) {
                SettingsCellText(title: title, subtitle: subtitle)
                    .lineLimit(1)
                Spacer(minLength: 0)
                if let value {
                    Text(value)
                        .font(.system(size: S.Group.valueSize))
                        .foregroundStyle(C.secondary)
                }
                SettingsChevron(colour: C.faint)
            }
            .padding(.horizontal, S.Group.padding)
            .frame(minHeight: subtitle == nil ? S.Group.cellHeight : S.Group.tallCellHeight)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

/// A red row: "Remove", "Cancel import".
struct ImportRedRow: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: S.Group.titleSize))
                .foregroundStyle(C.destructive)
                .padding(.horizontal, S.Group.padding)
                .frame(maxWidth: .infinity, minHeight: S.Group.cellHeight, alignment: .leading)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

/// A playlist's cover: 2 x 2 of its songs, one alone, or an empty box until the first is found.
struct ImportCover: View {
    let covers: [String]
    let size: CGFloat
    let radius: CGFloat

    var body: some View {
        switch CollageSelection.make(covers: covers) {
        case .placeholder:
            V.Colours.emptyCover
                .frame(width: size, height: size)
                .clipShape(.rect(cornerRadius: radius))
        case let .single(cover):
            CoverArt(url: URL(string: cover), size: size)
                .clipShape(.rect(cornerRadius: radius))
        case let .grid(four):
            CoverOrGrid(url: nil, grid: four, size: size)
                .clipShape(.rect(cornerRadius: radius))
        }
    }
}

/// "Finding songs", "52 of 86" and the bar.
struct ImportProgressBar: View {
    let done: Int
    let all: Int

    var body: some View {
        VStack(spacing: V.Progress.barGap) {
            HStack {
                Text(ImportStrings.finding)
                    .fontWeight(.medium)
                Spacer(minLength: 0)
                Text(ImportStrings.progress(done, of: all))
                    .monospacedDigit()
                    .foregroundStyle(C.secondary)
            }
            .font(.system(size: V.Progress.titleSize))
            .frame(height: V.Progress.rowHeight)
            Capsule()
                .fill(V.Colours.track)
                .frame(height: V.Progress.bar)
                .overlay(alignment: .leading) {
                    Rectangle()
                        .fill(AppAccent.color)
                        .scaleEffect(x: all > 0 ? CGFloat(done) / CGFloat(all) : 0, anchor: .leading)
                }
                .clipShape(.capsule)
                .animation(.linear(duration: 0.3), value: done)
        }
        .padding(.horizontal, V.side)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(ImportStrings.finding)
        .accessibilityValue(ImportStrings.progress(done, of: all))
    }
}

/// A song in an import's list: 56 high, as every song row.
struct ImportSongRow: View {
    enum End: Equatable {
        case nothing, tick, chevron
        case length(String)
    }

    /// Nil: it wasn't found, a box with a note.
    let cover: String?
    let title: String
    let line: String
    let end: End

    var body: some View {
        HStack(spacing: S.Row.gap) {
            if let cover {
                CoverArt(url: URL(string: cover), size: S.Row.cover)
                    .clipShape(.rect(cornerRadius: S.Row.coverRadius))
            } else {
                SymbolIcon(name: AppSymbol.note, width: V.List.noteWidth)
                    .foregroundStyle(V.Colours.emptyNote)
                    .frame(width: S.Row.cover, height: S.Row.cover)
                    .background(V.Colours.emptyCover, in: .rect(cornerRadius: S.Row.coverRadius))
            }
            VStack(alignment: .leading, spacing: S.Row.artistGap) {
                Text(title)
                    .font(.system(size: S.Row.titleSize))
                    .foregroundStyle(cover == nil ? V.Colours.dimmedTitle : C.text)
                Text(line)
                    .font(.system(size: S.Row.artistSize))
                    .foregroundStyle(C.rowSecondary)
            }
            .lineLimit(1)
            Spacer(minLength: 0)
            switch end {
            case .nothing: EmptyView()
            case .tick:
                SymbolIcon(name: AppSymbol.check, width: V.List.tickWidth)
                    .foregroundStyle(AppAccent.color)
            case .chevron:
                SettingsChevron(colour: C.faint)
                    .padding(.trailing, V.List.chevronInset)
            case let .length(text):
                Text(text)
                    .font(.system(size: S.Row.countSize))
                    .foregroundStyle(C.secondary)
            }
        }
        .padding(.horizontal, S.Row.side)
        .frame(height: S.Row.height)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

/// "Paste" in the link field. iOS's own button for it (`UIPasteControl`) would save its question "Allow Paste?", but
/// it often stays blank and dead on a page that was opened from another one.
struct PasteLinkButton: View {
    let onPaste: @MainActor (String) -> Void

    var body: some View {
        Button(action: paste) {
            Text(ImportStrings.paste)
                .font(.system(size: V.Paste.textSize, weight: .medium))
                .frame(width: V.Paste.width, height: V.Paste.height)
                .background(V.Colours.paste, in: .capsule)
                .contentShape(Rectangle().inset(by: -10))
        }
        .buttonStyle(.plain)
    }

    private func paste() {
        let onPaste = onPaste
        QueueTest.log("PASTE \(UIPasteboard.general.numberOfItems) items")
        for provider in UIPasteboard.general.itemProviders {
            QueueTest.log("PASTE provider \(provider.registeredTypeIdentifiers)")
            if provider.canLoadObject(ofClass: NSURL.self) {
                provider.loadObject(ofClass: NSURL.self) { @Sendable object, error in
                    QueueTest.log("PASTE address \(object.map { "\($0)" } ?? "-") \(error.map { "\($0)" } ?? "")")
                    guard let text = (object as? NSURL)?.absoluteString else { return }
                    Task { @MainActor in onPaste(text) }
                }
                return
            }
            if provider.canLoadObject(ofClass: NSString.self) {
                provider.loadObject(ofClass: NSString.self) { @Sendable object, error in
                    QueueTest.log("PASTE text \(object.map { "\($0)" } ?? "-") \(error.map { "\($0)" } ?? "")")
                    guard let text = object as? String else { return }
                    Task { @MainActor in onPaste(text) }
                }
                return
            }
        }
    }
}
