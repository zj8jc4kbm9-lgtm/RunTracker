import Foundation

/// A versioned model descriptor keeps model changes isolated from the coach UI and logic.
/// A future model can be added here without rewriting the rest of the app.
struct CoachModelDescriptor: Sendable {
    let version: String
    let displayName: String
    let repositoryID: String
    let fileName: String
    let expectedBytes: Int64
    let sha256: String
    let contextTokens: Int
    let downloadDescription: String

    var rootDirectory: URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return support
            .appendingPathComponent("RunTrackerModels", isDirectory: true)
            .appendingPathComponent(version, isDirectory: true)
    }

    var expectedFileURL: URL {
        rootDirectory
            .appendingPathComponent(repositoryID, isDirectory: true)
            .appendingPathComponent(fileName)
    }

    static let current = CoachModelDescriptor(
        version: "vento-coach-v3.1-2b",
        displayName: "Vento Coach 2B",
        repositoryID: "canivel/PaceMind-Qwen3.5-GGUF",
        fileName: "v3.1/pacemind-qwen3.5-2b-Q4_K_M.gguf",
        expectedBytes: 1_322_976_448,
        sha256: "41af2cbaf453e0c023b4aa9cabd5d713258b84ca65f3303c7a79d2d31fa0b0ef",
        contextTokens: 4096,
        downloadDescription: "1,32 ГБ · Q4_K_M · Apache 2.0"
    )
}
