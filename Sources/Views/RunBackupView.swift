import SwiftUI
import UniformTypeIdentifiers

struct RunBackupView: View {
    @ObservedObject var store: RunStore
    @State private var document: RunBackupDocument?
    @State private var exporting = false
    @State private var importing = false
    @State private var busy = false
    @State private var message: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Резервная копия", systemImage: "externaldrive").font(.headline)
            Text("Сохрани историю тренировок в Файлы или перенеси её на другой iPhone. Повторные записи не дублируются.").font(.caption).foregroundStyle(.secondary)
            HStack {
                Button("Экспорт") {
                    busy = true
                    Task { @MainActor in
                        defer { busy = false }
                        do {
                            let snapshot = store.runs
                            let data = try await Task.detached { try JSONEncoder().encode(snapshot) }.value
                            document = RunBackupDocument(data: data)
                            exporting = true
                        } catch { message = error.localizedDescription }
                    }
                }.modifier(RunGlassButton(prominent: true)).tint(.runAccent).foregroundStyle(.black)
                .disabled(!store.canWrite || store.runs.isEmpty)
                Button("Импорт") { importing = true }.modifier(RunGlassButton())
            }.disabled(busy || store.loading)
            if busy { ProgressView() }
            if let message { Text(message).font(.caption).foregroundStyle(.secondary) }
        }.frame(maxWidth: .infinity, alignment: .leading).padding(16)
        .background(.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 22))
        .fileExporter(isPresented: $exporting, document: document, contentType: .json, defaultFilename: "RunTracker-backup") { result in
            switch result {
            case .success: message = "Копия сохранена"
            case .failure(let error): message = error.localizedDescription
            }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
            busy = true
            Task { @MainActor in
                defer { busy = false }
                do {
                    let url = try result.get()
                    let runs = try await Task.detached {
                        let accessed = url.startAccessingSecurityScopedResource()
                        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
                        return try JSONDecoder().decode([RunRecord].self, from: Data(contentsOf: url))
                    }.value
                    if await store.mergeBackup(runs) { message = "История импортирована" }
                    else { message = store.errorMessage }
                } catch { message = "Не удалось импортировать: \(error.localizedDescription)" }
            }
        }
    }
}
struct RunBackupDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else { throw CocoaError(.fileReadCorruptFile) }
        self.data = data
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}
