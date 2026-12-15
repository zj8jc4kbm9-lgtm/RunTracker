import SwiftUI
import LocalLLMClient
import LocalLLMClientLlama

struct CoachChatView: View {
    let runs: [RunRecord]
    let settings: CoachSettings
    let tracking: Bool
    @State private var question = ""
    @State private var answer = ""
    @State private var busy = false
    @State private var error: String?
    @State private var job: Task<Void, Never>?
    @State private var consent = false
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("Локальный ИИ", systemImage: "sparkles").font(.headline)
            Text("Qwen 2.5 · 1.5B · Работает на устройстве. При первом запуске потребуется загрузка модели (около 1 ГБ).")
                .font(.caption).foregroundStyle(.secondary)
            if !consent {
                Button("Разрешить загрузку модели") { consent = true }
                    .modifier(RunGlassButton(prominent: true)).tint(.runAccent).foregroundStyle(.black)
            } else {
                TextField("Задай вопрос о тренировках", text: $question, axis: .vertical)
                    .lineLimit(2...5).textFieldStyle(.roundedBorder).disabled(busy || tracking)
                HStack {
                    Button("Спросить") { ask() }
                        .modifier(RunGlassButton(prominent: true)).tint(.runAccent).foregroundStyle(.black)
                        .disabled(busy || tracking || question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    if busy { ProgressView(); Button("Отмена") { job?.cancel() } }
                }
                if tracking { Text("ИИ отключён во время записи пробежки.").font(.caption).foregroundStyle(.secondary) }
                if !answer.isEmpty { Text(answer).font(.body).textSelection(.enabled) }
                if let error { Text(error).font(.caption).foregroundStyle(.secondary) }
            }
            Text("Модель может ошибаться. Она не изменяет план и не диагностирует травмы.").font(.caption2).foregroundStyle(.secondary)
        }.padding(16).background(.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 22))
        .onChange(of: tracking) { _, value in if value { job?.cancel() } }
        .onDisappear { job?.cancel() }
    }
    private func ask() {
        guard !busy, !tracking else { return }
        busy = true; error = nil; answer = ""
        let query = String(question.prefix(1000))
        let engine = CoachEngine(settings: settings, runs: runs)
        let recent = runs.prefix(5).map { String(format: "%.1f км, %.0f мин", $0.distanceKilometers, $0.duration / 60) }.joined(separator: "; ")
        let prompt = """
        Ты помощник по любительскому бегу. Отвечай кратко на русском. Не ставь диагнозы, не назначай лекарства, не обещай готовность к дистанции. При боли советуй прекратить нагрузку и оценить состояние. Не изменяй тренировочный план. Если данных мало, скажи об этом.
        Цель: \(settings.distance) км, срок \(settings.weeks) недель. База: \(engine.baseline) км/нед. Длинная недавняя: \(engine.longest) км. Усталость: \(settings.tired). Боль: \(settings.pain). Последние тренировки: \(recent).
        Вопрос: \(query)
        """
        job = Task { @MainActor in
            defer { busy = false; job = nil }
            do {
                let model = LLMSession.DownloadModel.llama(
                    id: "Qwen/Qwen2.5-1.5B-Instruct-GGUF",
                    model: "qwen2.5-1.5b-instruct-q4_k_m.gguf"
                )
                let session = LLMSession(model: model)
                for try await fragment in session.streamResponse(to: prompt) {
                    try Task.checkCancellation()
                    answer += fragment
                    if answer.count > 6000 { break }
                }
            } catch is CancellationError {
                error = "Генерация остановлена."
            } catch {
                self.error = "Не удалось запустить модель: \(error.localizedDescription)"
            }
        }
    }
}
