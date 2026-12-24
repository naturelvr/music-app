import SwiftUI

private typealias S = SettingsValues
private typealias C = SettingsValues.Colours
private typealias V = ImportValues

/// Settings > Import music (0.49.0): a playlist by link, everything else from the service's file.
struct ImportScreen: View {
    let imports: ImportModel
    let onOpen: (AppRoute) -> Void
    let onBack: () -> Void

    @State private var link = ""
    @State private var linkProblem: (what: String, help: String)?
    @State private var opening: Task<Void, Never>?
    @State private var showPicker = false
    @State private var isReading = false
    @State private var fileProblem: (what: String, help: String)?
    @State private var toRemove: ImportService?

    private var removeShown: Binding<Bool> {
        Binding(get: { toRemove != nil }, set: { if !$0 { toRemove = nil } })
    }

    var body: some View {
        SettingsPage(title: ImportStrings.title, onBack: onBack) {
            if !imports.unfinished.isEmpty {
                unfinished
                    .padding(.bottom, S.Group.gapAbove)
            }

            SettingsGroupLabel(text: ImportStrings.linkLabel)
            SettingsGroup { linkField }
            if let linkProblem {
                ImportProblemFoot(problem: linkProblem)
            } else {
                SettingsFoot(text: ImportStrings.linkFoot)
            }

            SettingsGroupLabel(text: ImportStrings.everythingLabel)
                .padding(.top, S.Group.gapAbove)
            SettingsGroup { fileRow }
            if let fileProblem {
                ImportProblemFoot(problem: fileProblem)
            } else {
                SettingsFoot(text: ImportStrings.chooseFoot)
            }

            SettingsGroupLabel(text: ImportStrings.getLabel)
                .padding(.top, S.Group.gapAbove)
            SettingsGroup {
                ForEach(ImportService.allCases, id: \.self) { service in
                    if service != ImportService.allCases.first { SettingsDivider() }
                    ImportLinkRow(title: service.name, value: ImportModel.testedFiles.contains(service) ? nil : ImportStrings.beta) {
                        onOpen(.importGuide(service))
                    }
                }
            }
            SettingsFoot(text: ImportStrings.getFoot)

            if !imports.history.lines.isEmpty { history }
        }
        .scrollDismissesKeyboard(.immediately)
        .task {
            // The rows move the page, so they come once it has come in.
            try? await Task.sleep(for: .milliseconds(400))
            await imports.history.read()
        }
        .onDisappear { opening?.cancel() }
        .fileImporter(isPresented: $showPicker, allowedContentTypes: ImportFiles.types, allowsMultipleSelection: true) { result in
            switch result {
            case let .success(files): read(files)
            case let .failure(error):
                if (error as? CocoaError)?.code != .userCancelled { fileProblem = ImportStrings.fileProblem(error) }
            }
        }
        .alert(toRemove.map(ImportStrings.removeTitle) ?? "", isPresented: removeShown, presenting: toRemove) { service in
            Button(ImportStrings.remove, role: .destructive) { Task { await imports.history.remove(service) } }
            Button(SettingsStrings.cancel, role: .cancel) {}
        } message: { _ in
            Text(ImportStrings.removeMessage)
        }
    }

    /// Imports that are running, or wait for the person.
    private var unfinished: some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingsGroupLabel(text: ImportStrings.unfinishedLabel)
            SettingsGroup {
                ForEach(imports.unfinished) { job in
                    if job.id != imports.unfinished.first?.id { SettingsDivider() }
                    ImportLinkRow(title: job.name, subtitle: ImportStrings.status(job, isCurrent: job.id == imports.current?.id)) {
                        onOpen(.importJob(job.id))
                    }
                }
            }
        }
    }

    // MARK: Link

    private var linkField: some View {
        HStack(spacing: S.Group.gap) {
            TextField(ImportStrings.linkHint, text: $link,
                      prompt: Text(ImportStrings.linkHint).foregroundStyle(V.Colours.hint))
                .font(.system(size: S.Group.titleSize))
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.go)
                .onSubmit { open(link) }
                .onChange(of: link) { old, new in
                    // Pasted by holding the field: starts by itself, as with the button.
                    if opening == nil, new.count - old.count > 8 { open(new) }
                    if new.isEmpty { linkProblem = nil }
                }
            if opening != nil {
                ProgressView()
                    .controlSize(.small)
                    .padding(.trailing, V.Paste.clearRight)
            } else if link.isEmpty {
                PasteLinkButton { pasted in
                    switch pasted {
                    case let .success(text): open(text)
                    case let .failure(problem): linkProblem = ImportStrings.pasteProblem(problem)
                    }
                }
                    .padding(.trailing, V.Paste.right)
            } else {
                Button { link = "" } label: {
                    SymbolIcon(name: AppSymbol.clear, width: V.Paste.clear)
                        .foregroundStyle(C.faint)
                        .frame(width: V.Paste.clear, height: S.Group.cellHeight)
                        .contentShape(Rectangle().inset(by: -13))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(ImportStrings.clearLink)
                .padding(.trailing, V.Paste.clearRight)
            }
        }
        .padding(.leading, S.Group.padding)
        .frame(height: S.Group.cellHeight)
    }

    /// Reads the playlist and opens its page, where its songs are being found.
    private func open(_ pasted: String) {
        let text = pasted.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, opening == nil else { return }
        linkProblem = nil
        opening = Task {
            defer { opening = nil }
            // As drawn: the address without "https://".
            link = ["https://", "http://"].first { text.lowercased().hasPrefix($0) }.map { String(text.dropFirst($0.count)) } ?? text
            do throws(ImportRequests.Problem) {
                let id = try await imports.start(link: text)
                guard !Task.isCancelled else { return }
                link = ""
                onOpen(.importJob(id))
            } catch {
                if !Task.isCancelled { linkProblem = ImportStrings.linkProblem(error) }
            }
        }
    }

    // MARK: File

    private var fileRow: some View {
        Button { if let file = QueueTest.file { read([file]) } else { showPicker = true } } label: {
            HStack(spacing: S.Group.gap) {
                SettingsCellText(title: ImportStrings.chooseFile, subtitle: nil)
                Spacer(minLength: 0)
                if isReading { ProgressView().controlSize(.small) }
            }
            .padding(.horizontal, S.Group.padding)
            .frame(minHeight: S.Group.cellHeight)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(isReading)
    }

    private func read(_ files: [URL]) {
        guard !files.isEmpty, !isReading else { return }
        fileProblem = nil
        isReading = true
        Task {
            defer { isReading = false }
            do {
                try await imports.open(files)
                onOpen(.importFile)
            } catch {
                fileProblem = ImportStrings.fileProblem(error)
            }
        }
    }

    // MARK: Imported history

    private var history: some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingsGroupLabel(text: ImportStrings.historyLabel)
            VStack(spacing: S.Group.gap) {
                ForEach(imports.history.lines) { line in
                    SettingsGroup {
                        SettingsCellText(title: line.service.name, subtitle: ImportStrings.plays(line.plays, line.span))
                            .padding(.horizontal, S.Group.padding)
                            .frame(minHeight: S.Group.tallCellHeight)
                        SettingsDivider()
                        ImportRedRow(title: ImportStrings.remove) { toRemove = line.service }
                    }
                }
            }
        }
        .padding(.top, S.Group.gapAbove)
    }
}

/// How to get a service's file, one short page each.
struct ImportGuideScreen: View {
    let service: ImportService
    let onBack: () -> Void

    @Environment(\.openURL) private var openURL

    var body: some View {
        let guide = ImportStrings.guide(service)
        SettingsPage(title: service.name, onBack: onBack) {
            SettingsGroup {
                ForEach(Array(guide.steps.enumerated()), id: \.offset) { index, step in
                    if index > 0 {
                        C.divider
                            .frame(height: 1)
                            .padding(.leading, V.Guide.divider)
                    }
                    HStack(alignment: .top, spacing: V.Guide.gap) {
                        Text("\(index + 1)")
                            .font(.system(size: V.Guide.numberSize, weight: .semibold))
                            .frame(width: V.Guide.number, height: V.Guide.number)
                            .background(C.iconFill, in: .circle)
                            .padding(.top, V.Guide.numberTop)
                        Text(Self.styled(step))
                            .font(.system(size: V.Guide.textSize))
                            .lineSpacing(V.Guide.lineSpacing)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.vertical, V.Guide.textPadding)
                    }
                    .padding(.horizontal, S.Group.padding)
                    .accessibilityElement(children: .combine)
                }
            }
            ImportPill(title: guide.button) {
                if let page = URL(string: guide.address) { openURL(page) }
            }
            .padding(.top, V.Guide.buttonGap)
            VStack(alignment: .leading, spacing: V.Guide.paragraphGap) {
                Text(guide.note)
                Text(guide.privacy)
            }
            .font(.system(size: S.Foot.size))
            .foregroundStyle(C.foot)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, S.Foot.side)
            .padding(.top, V.Guide.noteGap)
        }
    }

    /// **Bold** words are what is written on the service's page.
    private static func styled(_ step: String) -> AttributedString {
        guard var text = try? AttributedString(markdown: step) else { return AttributedString(step) }
        for run in text.runs where run.inlinePresentationIntent?.contains(.stronglyEmphasized) == true {
            text[run.range].inlinePresentationIntent = nil
            text[run.range].font = .system(size: V.Guide.textSize, weight: .semibold)
        }
        return text
    }
}
