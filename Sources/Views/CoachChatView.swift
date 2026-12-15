import SwiftUI

struct CoachChatView: View {
    @ObservedObject var ai: CoachAIManager
    let runs: [RunRecord]
    let settings: CoachSettings
    let planWeeks: Int?
    let tracking: Bool
    @State private var question = ""
    @State private var answer = ""
    @State private var busy = false
    @State private var error: String?
    @State private var job: Task<Void, Never>?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("Локальный ИИ-тренер", systemImage: "sparkles").font(.headline)
            Text("Задавай вопросы о подготовке. Модель учитывает твои цели и последние пробежки.")
                .font(.caption).foregroundStyle(.secondary)
            TextField("Например: почему на этой неделе меньше километров?", text: $question, axis: .vertical)
                .lineLimit(2...5).textFieldStyle(.roundedBorder).disabled(busy || tracking || ai.isGeneratingPlan)
            HStack {
                Button {
                    ask()
                } label: {
                    Label("Спросить тренера", systemImage: "paperplane.fill")
                }
                .modifier(RunGlassButton(prominent: true)).tint(.runAccent).foregroundStyle(.black)
                .disabled(busy || tracking || ai.isGeneratingPlan || question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                if busy {
                    ProgressView()
                    Button("Отмена") { job?.cancel() }
                }
            }
            if tracking || ai.isGeneratingPlan {
                Text(tracking ? "Общение с ИИ приостанавливается во время записи пробежки." : "Тренер занят составлением плана.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if !answer.isEmpty {
                Text(answer).font(.body).textSelection(.enabled)
                    .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                    .background(.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 16))
            }
            if let error {
                Text(error).font(.caption).foregroundStyle(.red)
            }
            Text("ИИ может ошибаться. Он не ставит диагнозы и не заменяет медицинскую оценку.")
                .font(.caption2).foregroundStyle(.secondary)
        }
        .padding(16).background(.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 22))
        .onChange(of: tracking) { _, value in if value { job?.cancel() } }
        .onDisappear { job?.cancel() }
    }

    private func ask() {
        guard !busy, !tracking else { return }
        busy = true
        error = nil
        answer = ""
        let query = String(question.prefix(1000))
        let engine = CoachEngine(settings: settings, runs: runs)
        let durationContext = planWeeks.map { "ИИ рекомендовал срок подготовки: \($0) недель." }
            ?? settings.raceDate.map { "Дата целевого старта: \($0.formatted(date: .numeric, time: .omitted))." }
            ?? "Срок подготовки ещё не рассчитан; ИИ должен определить его по истории и цели."
        let recent = runs.sorted { $0.startedAt > $1.startedAt }.prefix(8).map {
            String(format: "%.1f км, %.0f мин", $0.distanceKilometers, $0.duration / 60)
        }.joined(separator: "; ")
        let prompt = """
        Контекст пользователя RunTracker:
        Целевая дистанция: \(settings.distance) км.
        \(durationContext)
        Средний недельный объём за последние 28 дней: \(String(format: "%.1f", engine.baseline)) км.
        Самая длинная пробежка за последние 28 дней: \(String(format: "%.1f", engine.longest)) км.
        Дни бега: \(settings.weekdays.sorted()).
        Повышенная усталость: \(settings.tired).
        Новая или усиливающаяся боль: \(settings.pain).
        Последние тренировки: \(recent.isEmpty ? "нет данных" : recent).
        
        Вопрос пользователя: \(query)
        Ответь по-русски, кратко и предметно. Отделяй данные от предположений. Не ставь диагнозы, не назначай лекарства и не обещай готовность к старту. При боли не советуй тренироваться через неё.
        """
        job = Task { @MainActor in
            defer { busy = false; job = nil }
            do {
                answer = try await ai.respond(to: prompt)
            } catch is CancellationError {
                error = "Запрос отменён."
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}
