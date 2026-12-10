import SwiftUI
import UniformTypeIdentifiers

struct PrimeDonutBackupDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var data: Data

    init(data: Data) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        self.data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

struct BackupRestoreView: View {
    @Environment(AppDependencies.self) private var deps
    @State private var showExporter = false
    @State private var showImporter = false
    @State private var exportDocument = PrimeDonutBackupDocument(data: Data())
    @State private var statusMessage: String?

    var body: some View {
        Form {
            Section {
                Text(deps.l10n.localized("settings.backup.hint"))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section {
                Button(deps.l10n.localized("settings.backup.export")) {
                    if let data = try? deps.configStore.exportBackupData() {
                        exportDocument = PrimeDonutBackupDocument(data: data)
                        showExporter = true
                    }
                }

                Button(deps.l10n.localized("settings.backup.import")) {
                    showImporter = true
                }
            }

            if let statusMessage {
                Section {
                    Text(statusMessage)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle(deps.l10n.localized("settings.backup.title"))
        .fileExporter(
            isPresented: $showExporter,
            document: exportDocument,
            contentType: .json,
            defaultFilename: "PrimeDonut-Backup.json"
        ) { result in
            if case .failure(let err) = result {
                statusMessage = err.localizedDescription
            }
        }
        .fileImporter(
            isPresented: $showImporter,
            allowedContentTypes: [.json],
            allowsMultipleSelection: false
        ) { result in
            guard case .success(let urls) = result, let url = urls.first else { return }
            let accessed = url.startAccessingSecurityScopedResource()
            defer {
                if accessed { url.stopAccessingSecurityScopedResource() }
            }
            do {
                let data = try Data(contentsOf: url)
                try deps.configStore.importBackupData(data)
                deps.l10n.selectedLanguage = deps.configStore.language
                statusMessage = deps.l10n.localized("common.done")
            } catch {
                statusMessage = error.localizedDescription
            }
        }
    }
}
