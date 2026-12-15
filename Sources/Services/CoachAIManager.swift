import Foundation
import Combine
import LocalLLMClient
import LocalLLMClientLlama

@MainActor
final class CoachAIManager: ObservableObject {
    @Published private(set) var isReady = false
    @Published private(set) var isDownloading = false
    @Published private(set) var downloadProgress = 0.0
    @Published private(set) var errorMessage: String?

    private let model: LLMSession.DownloadModel
    private var chatSession: LLMSession?

    init() {
        model = LLMSession.DownloadModel.llama(
            id: "Qwen/Qwen2.5-1.5B-Instruct-GGUF",
            model: "qwen2.5-1.5b-instruct-q4_k_m.gguf",
            parameter: .init(context: 8192, temperature: 0.25, topK: 40, topP: 0.9)
        )
        isReady = model.isDownloaded
        if isReady {
            chatSession = LLMSession(model: model, messages: [.system(Self.chatSystemPrompt)])
        }
    }

    var modelSizeDescription: String { "Около 1 ГБ · загрузка один раз" }

    func download() async {
        guard !isDownloading, !isReady else { return }
        isDownloading = true
        downloadProgress = 0
        errorMessage = nil
        defer { isDownloading = false }
        do {
            try await model.downloadModel { [weak self] progress in
                await self?.updateProgress(progress)
            }
            isReady = model.isDownloaded
            guard isReady else {
                errorMessage = "Загрузка завершилась, но файл модели не найден. Попробуй ещё раз."
                return
            }
            chatSession = LLMSession(model: model, messages: [.system(Self.chatSystemPrompt)])
        } catch {
            errorMessage = "Не удалось загрузить модель: \(error.localizedDescription)"
        }
    }

    private func updateProgress(_ value: Double) {
        downloadProgress = min(1, max(0, value))
    }

    func respond(to prompt: String) async throws -> String {
        guard isReady, model.isDownloaded else { throw CoachAIError.modelNotInstalled }
        if chatSession == nil {
            chatSession = LLMSession(model: model, messages: [.system(Self.chatSystemPrompt)])
        }
        guard let chatSession else { throw CoachAIError.modelNotInstalled }
        return try await chatSession.respond(to: prompt)
    }

    func generatePlan(settings: CoachSettings, runs: [RunRecord], from startDate: Date = Date()) async throws -> [CoachWorkout] {
        guard isReady, model.isDownloaded else { throw CoachAIError.modelNotInstalled }
        guard !settings.pain else { throw CoachAIError.pain }
        let engine = CoachEngine(settings: settings, runs: runs)
        guard engine.baseline > 0 else { throw CoachAIError.missingBase }
        guard settings.weekdays.count >= 2 else { throw CoachAIError.tooFewDays }

        let history = runs.sorted { $0.startedAt > $1.startedAt }.prefix(12).map { run in
            let pace = run.averagePaceSecondsPerKilometer.map { String(format: "%.0f сек/км", $0) } ?? "нет данных"
            return "\(run.startedAt.formatted(date: .numeric, time: .omitted)): \(String(format: "%.2f", run.distanceKilometers)) км, \(Int(run.duration / 60)) мин, темп \(pace)"
        }.joined(separator: "\n")
        let dayNames = settings.weekdays.sorted().map { "\($0)=\(Self.weekdayName($0))" }.joined(separator: ", ")
        let prompt = """
        Составь индивидуальную программу беговых тренировок. Верни ТОЛЬКО валидный JSON, без Markdown и пояснений вне JSON.
        Профиль:
        - Целевая дистанция: \(settings.distance) км.
        - Продолжительность подготовки: \(settings.weeks) недель.
        - Доступные дни: \(dayNames). Нумерация weekday: 1=воскресенье, 2=понедельник, 3=вторник, 4=среда, 5=четверг, 6=пятница, 7=суббота.
        - Средний объём за последние 28 дней: \(String(format: "%.1f", engine.baseline)) км в неделю.
        - Самая длинная пробежка за последние 28 дней: \(String(format: "%.1f", engine.longest)) км.
        - Повышенная усталость: \(settings.tired ? "да" : "нет").
        - Новая или усиливающаяся боль: нет. Если в профиле указана боль, план не создавай.
        - Последние тренировки:\n\(history.isEmpty ? "История пока отсутствует." : history)
        
        Правила:
        1. Создай ровно одну тренировку на каждый выбранный день каждой недели: всего \(settings.weeks * settings.weekdays.count) тренировок.
        2. Сохраняй доступные дни, не ставь тренировки в другие дни.
        3. Чередуй лёгкие, длительные и, если база позволяет, умеренные темповые/интервальные занятия. Не назначай тяжёлые тренировки подряд.
        4. Постепенно развивай объём, предусматривай разгрузочные недели примерно каждые 3-4 недели и снижение нагрузки перед целевым стартом.
        5. Не делай резких скачков недельного километража. Первая неделя должна быть близка к текущему среднему объёму \(String(format: "%.1f", engine.baseline)) км/нед.
        6. Длительная пробежка не должна превышать 50 процентов недельного объёма; не назначай тренировочную дистанцию более 45 км за одно занятие.
        7. Если база недостаточна для цели, прямо укажи это в explanation первой недели и составь осторожный базовый план, не обещая готовность к старту.
        8. При усталости снизь объём и интенсивность. Не назначай спринты.
        9. Интервалы указывай только для качественной тренировки. Разминка и заминка обязательны.
        10. Значения kilometers должны быть числами в километрах, не строками. Все тренировки должны иметь положительную дистанцию.
        
        Формат:
        {
          "workouts": [
            {
              "week": 1,
              "weekday": 2,
              "type": "Лёгкий бег",
              "distanceKm": 5.0,
              "explanation": "Комфортный разговорный темп.",
              "intervals": null
            },
            {
              "week": 1,
              "weekday": 5,
              "type": "Интервальная",
              "distanceKm": 7.0,
              "explanation": "Контролируемая работа без спринта.",
              "intervals": {
                "warmup": 600,
                "effort": 60,
                "recovery": 120,
                "repetitions": 4,
                "cooldown": 600
              }
            }
          ]
        }
        Верни все \(settings.weeks * settings.weekdays.count) занятия. Не сокращай программу и не используй многоточия.
        """
        let planSession = LLMSession(model: model, messages: [.system("Ты опытный, осторожный помощник по беговой подготовке. Соблюдай ограничения пользователя и возвращай только запрошенный JSON.")])
        let raw = try await planSession.respond(to: prompt)
        return try Self.decodeAndValidate(raw, settings: settings, baseline: engine.baseline, startDate: startDate)
    }

    private static func decodeAndValidate(_ raw: String, settings: CoachSettings, baseline: Double, startDate: Date) throws -> [CoachWorkout] {
        guard let first = raw.firstIndex(of: "{"), let last = raw.lastIndex(of: "}"), first <= last else {
            throw CoachAIError.invalidResponse
        }
        let data = Data(raw[first...last].utf8)
        let decoded: AIPlanEnvelope
        do { decoded = try JSONDecoder().decode(AIPlanEnvelope.self, from: data) }
        catch { throw CoachAIError.invalidResponse }

        let expected = settings.weeks * settings.weekdays.count
        guard decoded.workouts.count == expected else { throw CoachAIError.incompletePlan }
        var seen = Set<String>()
        var weeklyTotals: [Int: Double] = [:]
        var weeklyLongest: [Int: Double] = [:]
        for item in decoded.workouts {
            guard (1...settings.weeks).contains(item.week),
                  settings.weekdays.contains(item.weekday),
                  item.distanceKm.isFinite, (1...45).contains(item.distanceKm),
                  !item.type.isEmpty, !item.explanation.isEmpty else {
                throw CoachAIError.unsafePlan
            }
            let key = "\(item.week)-\(item.weekday)"
            guard seen.insert(key).inserted else { throw CoachAIError.incompletePlan }
            weeklyTotals[item.week, default: 0] += item.distanceKm
            weeklyLongest[item.week] = max(weeklyLongest[item.week] ?? 0, item.distanceKm)
            if let interval = item.intervals {
                guard (0...1800).contains(interval.warmup),
                      (15...1800).contains(interval.effort),
                      (15...900).contains(interval.recovery),
                      (1...12).contains(interval.repetitions),
                      (0...1800).contains(interval.cooldown) else {
                    throw CoachAIError.unsafePlan
                }
            }
        }
        guard seen.count == expected else { throw CoachAIError.incompletePlan }
        var peak = baseline
        for week in 1...settings.weeks {
            let total = weeklyTotals[week] ?? 0
            guard total > 0, total <= max(baseline * 1.2, baseline + 5),
                  total <= peak * 1.2,
                  (weeklyLongest[week] ?? 0) <= total * 0.5 else {
                throw CoachAIError.unsafePlan
            }
            peak = max(peak, total)
        }

        let calendar = Calendar.current
        let firstWeek = calendar.dateInterval(of: .weekOfYear, for: calendar.startOfDay(for: startDate))?.start ?? calendar.startOfDay(for: startDate)
        return decoded.workouts.sorted {
            ($0.week, $0.weekday) < ($1.week, $1.weekday)
        }.compactMap { item in
            let weekdayOffset = (item.weekday - calendar.component(.weekday, from: firstWeek) + 7) % 7
            guard let date = calendar.date(byAdding: .day, value: (item.week - 1) * 7 + weekdayOffset, to: firstWeek) else { return nil }
            let intervals = item.intervals.map {
                IntervalPlan(enabled: true, warmup: $0.warmup, effort: $0.effort, recovery: $0.recovery, repetitions: $0.repetitions, cooldown: $0.cooldown)
            } ?? IntervalPlan()
            return CoachWorkout(day: date, title: item.type, kilometers: item.distanceKm, explanation: item.explanation, intervals: intervals)
        }
    }

    private static func weekdayName(_ value: Int) -> String {
        switch value {
        case 1: "воскресенье"
        case 2: "понедельник"
        case 3: "вторник"
        case 4: "среда"
        case 5: "четверг"
        case 6: "пятница"
        case 7: "суббота"
        default: "неизвестный день"
        }
    }

    private static let chatSystemPrompt = """
    Ты локальный ИИ-помощник RunTracker по любительскому бегу. Отвечай по-русски, конкретно и без выдуманных данных. Не ставь диагнозы, не назначай лекарства и не обещай готовность к старту. При боли рекомендуй остановить нагрузку и обратиться за медицинской оценкой при необходимости. Различай фактические данные тренировок и предположения.
    """
}

private struct AIPlanEnvelope: Decodable {
    let workouts: [AIWorkout]
}
private struct AIWorkout: Decodable {
    let week: Int
    let weekday: Int
    let type: String
    let distanceKm: Double
    let explanation: String
    let intervals: AIInterval?
}
private struct AIInterval: Decodable {
    let warmup: Int
    let effort: Int
    let recovery: Int
    let repetitions: Int
    let cooldown: Int
}

enum CoachAIError: LocalizedError {
    case modelNotInstalled
    case pain
    case missingBase
    case tooFewDays
    case invalidResponse
    case incompletePlan
    case unsafePlan

    var errorDescription: String? {
        switch self {
        case .modelNotInstalled: "Сначала загрузи модель ИИ."
        case .pain: "При новой или усиливающейся боли генерация плана заблокирована."
        case .missingBase: "Недостаточно данных. Запиши пробежки или укажи базовый недельный километраж."
        case .tooFewDays: "Выбери минимум два тренировочных дня."
        case .invalidResponse: "ИИ вернул ответ в неверном формате. Попробуй ещё раз."
        case .incompletePlan: "ИИ создал неполный план. Попробуй ещё раз или сократи срок подготовки."
        case .unsafePlan: "План не прошёл проверку безопасности по объёму или интервалам. Попробуй ещё раз."
        }
    }
}
