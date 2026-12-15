import Foundation
import VentoRuntime

private struct VentoRuntimeError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

// All llama operations run off the main actor. Only one model and context are
// resident at a time; the context is reset for each request.
actor VentoInference {
    private var handle: OpaquePointer?
    private var loadedURL: URL?
    private var loadedContext = 0

    func generate(url: URL, context: Int, prompt: String, json: Bool) throws -> String {
        if handle == nil || loadedURL != url || loadedContext != context {
            if let handle { vento_close(handle) }
            handle = nil
            var error: UnsafeMutablePointer<CChar>?
            let opened = url.path.withCString { vento_open($0, Int32(context), &error) }
            defer { if let error { vento_free_string(error) } }
            guard let opened else {
                throw VentoRuntimeError(message: error.map { String(cString: $0) } ?? "Не удалось загрузить Vento.")
            }
            handle = opened
            loadedURL = url
            loadedContext = context
        }
        guard let handle else { throw VentoRuntimeError(message: "Модель не загружена.") }
        var error: UnsafeMutablePointer<CChar>?
        let result = prompt.withCString { vento_generate(handle, $0, json ? 1 : 0, json ? 3000 : 1024, &error) }
        defer {
            if let result { vento_free_string(result) }
            if let error { vento_free_string(error) }
        }
        guard let result else {
            throw VentoRuntimeError(message: error.map { String(cString: $0) } ?? "Ошибка локальной генерации.")
        }
        return String(cString: result)
    }

    func unload() {
        if let handle { vento_close(handle) }
        handle = nil
        loadedURL = nil
    }
}

@MainActor
final class CoachLocalSession {
    enum Message {
        case system(String), user(String), assistant(String)
        var formatted: String {
            switch self {
            case .system(let text): return "<|im_start|>system\n\(Self.clean(text))<|im_end|>\n"
            case .user(let text): return "<|im_start|>user\n\(Self.clean(text))<|im_end|>\n"
            case .assistant(let text): return "<|im_start|>assistant\n\(Self.clean(text))<|im_end|>\n"
            }
        }
        private static func clean(_ text: String) -> String {
            text.replacingOccurrences(of: "<|im_start|>", with: "").replacingOccurrences(of: "<|im_end|>", with: "")
        }
    }
    var messages: [Message]
    let inference: VentoInference
    let url: URL
    let context: Int
    let json: Bool

    init(inference: VentoInference, url: URL, context: Int, json: Bool, messages: [Message]) {
        self.inference = inference
        self.url = url
        self.context = context
        self.json = json
        self.messages = messages
    }

    func respond(to text: String) async throws -> String {
        let recent = Array(messages.dropFirst().suffix(6))
        let history = json ? Array(messages.prefix(1)) : Array(messages.prefix(1)) + recent
        let request = (history + [.user(text)]).map(\.formatted).joined()
            + "<|im_start|>assistant\n<think>\n\n</think>\n\n"
        let answer = try await inference.generate(url: url, context: context, prompt: request, json: json)
        if !json { messages = history + [.user(text), .assistant(answer)] }
        return answer
    }
}

// URLSession moves the downloaded file from its temporary location before
// returning; no second 1.3 GB copy is required.
final class VentoDownloadDelegate: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let destination: URL
    private let progress: @Sendable (Double) -> Void
    private var completion: CheckedContinuation<Void, Error>?
    private var result: Result<Void, Error>?

    init(destination: URL, progress: @escaping @Sendable (Double) -> Void) {
        self.destination = destination
        self.progress = progress
    }

    func download(from url: URL) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            completion = continuation
            let session = URLSession(configuration: .default, delegate: self, delegateQueue: nil)
            session.downloadTask(with: url).resume()
            session.finishTasksAndInvalidate()
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        if totalBytesExpectedToWrite > 0 { progress(Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)) }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        do {
            guard let response = downloadTask.response as? HTTPURLResponse, (200...299).contains(response.statusCode) else {
                throw VentoRuntimeError(message: "Не удалось скачать модель: ошибка HTTP.")
            }
            let fm = FileManager.default
            try fm.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
            if fm.fileExists(atPath: destination.path) { try fm.removeItem(at: destination) }
            try fm.moveItem(at: location, to: destination)
            result = .success(())
        } catch { result = .failure(error) }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let completion else { return }
        self.completion = nil
        if let error { completion.resume(throwing: error) }
        else { completion.resume(with: result ?? .failure(VentoRuntimeError(message: "Загрузка модели не завершена."))) }
    }
}
