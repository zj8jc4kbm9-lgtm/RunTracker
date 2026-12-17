import Foundation

enum RunFiles {
    // A protected or unreadable file must not masquerade as an empty collection.
    static func read<Value: Decodable>(_ type: Value.Type, from url: URL) throws -> Value? {
        do {
            let data = try Data(contentsOf: url)
            return try JSONDecoder().decode(type, from: data)
        } catch CocoaError.fileReadNoSuchFile {
            return nil
        }
    }

    static func write<Value: Encodable>(_ value: Value, to url: URL) throws {
        let data = try JSONEncoder().encode(value)
        try data.write(to: url, options: [.atomic])
    }

    static func checkpoint(at url: URL) throws -> ActiveRunSnapshot? {
        guard let snapshot = try read(ActiveRunSnapshot.self, from: url) else { return nil }
        guard snapshot.isRestorable else { throw CocoaError(.fileReadCorruptFile) }
        return snapshot
    }

    // Preserve malformed checkpoints separately before allowing a new recording.
    static func preserveDamagedCheckpoint(at url: URL) throws -> URL {
        let copy = url.deletingLastPathComponent().appendingPathComponent("active-run-\(UUID().uuidString).damaged")
        try FileManager.default.moveItem(at: url, to: copy)
        return copy
    }
}
