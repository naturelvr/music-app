import SwiftUI

/// Opens a backup (Settings > Storage, and the first start): iOS's file picker, the question, then what is
/// missing is added.
struct BackupImporter: ViewModifier {
    let backup: Backup
    @Binding var isPicking: Bool
    @Binding var isBusy: Bool
    let onAdded: (Backup.Added) -> Void

    @State private var picked: BackupFile?
    @State private var showConfirm = false
    @State private var problem = ""
    @State private var showProblem = false

    func body(content: Content) -> some View {
        content
            .fileImporter(isPresented: $isPicking, allowedContentTypes: [.json]) { result in
                switch result {
                case let .success(url): read(url)
                case let .failure(error):
                    if !BackupSection.isCancel(error) { fail(BackupStrings.readFailed) }
                }
            }
            .alert(BackupStrings.importTitle, isPresented: $showConfirm, presenting: picked) { file in
                Button(BackupStrings.importButton) { restore(file) }
                Button(SettingsStrings.cancel, role: .cancel) {}
            } message: { file in
                Text(BackupStrings.importMessage(file))
            }
            // On a view of its own: of two alerts on one view only the last is shown.
            .background {
                Color.clear
                    .alert(BackupStrings.failedTitle, isPresented: $showProblem) {
                        Button(BackupStrings.ok, role: .cancel) {}
                    } message: {
                        Text(problem)
                    }
            }
    }

    private func read(_ url: URL) {
        isBusy = true
        Task {
            defer { isBusy = false }
            // The file picker is still closing; an alert shown during that would be lost.
            async let closed: Void? = try? Task.sleep(for: .milliseconds(600))
            do {
                let file = try await Backup.read(url)
                _ = await closed
                picked = file
                showConfirm = true
            } catch {
                _ = await closed
                switch error as? BackupFile.ReadError {
                case .notABackup: fail(BackupStrings.notABackup)
                case .newerVersion: fail(BackupStrings.newerVersion)
                case nil: fail(BackupStrings.readFailed)
                }
            }
        }
    }

    private func restore(_ file: BackupFile) {
        isBusy = true
        Task {
            let added = await backup.restore(file)
            picked = nil
            isBusy = false
            onAdded(added)
        }
    }

    private func fail(_ text: String) {
        problem = text
        showProblem = true
    }
}
