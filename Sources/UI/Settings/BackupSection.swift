import SwiftUI

/// "Backup" on the Storage page (0.27.0, `design/phase5/BackupDemo.html`): Export opens iOS's save
/// screen, Import its file picker, then asks and adds what's missing.
struct BackupSection: View {
    let backup: Backup
    let showToast: (String) -> Void

    private typealias S = SettingsValues
    private typealias C = SettingsValues.Colours

    @AppStorage(Backup.lastExportKey) private var lastExport: Double = 0
    @State private var document: BackupDocument?
    @State private var showExporter = false
    @State private var showImporter = false
    @State private var problem = ""
    @State private var showProblem = false
    @State private var busy = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingsGroupLabel(text: BackupStrings.title)
            SettingsGroup {
                exportRow
                SettingsDivider()
                importRow
            }
            SettingsFoot(text: BackupStrings.foot)
        }
        .disabled(busy)
        .alert(BackupStrings.failedTitle, isPresented: $showProblem) {
            Button(BackupStrings.ok, role: .cancel) {}
        } message: {
            Text(problem)
        }
    }

    private var exportRow: some View {
        Button(action: export) {
            SettingsCellText(title: BackupStrings.export,
                             subtitle: BackupStrings.last(lastExport > 0 ? Date(timeIntervalSince1970: lastExport) : nil))
                .padding(.horizontal, S.Group.padding)
                .frame(maxWidth: .infinity, minHeight: S.Group.tallCellHeight, alignment: .leading)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .fileExporter(isPresented: $showExporter, document: document, contentType: .json,
                      defaultFilename: BackupStrings.fileName()) { result in
            document = nil
            switch result {
            case .success:
                lastExport = Date().timeIntervalSince1970
                showToast(BackupStrings.saved)
            case let .failure(error):
                if !Self.isCancel(error) { fail(BackupStrings.exportFailed) }
            }
        }
    }

    private var importRow: some View {
        Button { showImporter = true } label: {
            SettingsCellText(title: BackupStrings.importBackup, subtitle: nil)
                .padding(.horizontal, S.Group.padding)
                .frame(maxWidth: .infinity, minHeight: S.Group.cellHeight, alignment: .leading)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .modifier(BackupImporter(backup: backup, isPicking: $showImporter, isBusy: $busy) { showToast(BackupStrings.added($0)) })
    }

    private func export() {
        busy = true
        Task {
            defer { busy = false }
            do {
                document = BackupDocument(data: try await backup.make())
                showExporter = true
            } catch {
                fail(BackupStrings.exportFailed)
            }
        }
    }

    static func isCancel(_ error: any Error) -> Bool {
        (error as? CocoaError)?.code == .userCancelled
    }

    private func fail(_ text: String) {
        problem = text
        showProblem = true
    }
}
