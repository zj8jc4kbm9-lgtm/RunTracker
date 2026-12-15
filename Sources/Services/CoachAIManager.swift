import Foundation
import Combine
import CryptoKit

@MainActor
final class CoachAIManager: ObservableObject {
    @Published private(set) var isReady = false
    @Published private(set) var isDownloading = false
    @Published private(set) var isGeneratingPlan = false
    @Published private(set) var isResponding = false
    @Published private(set) var downloadProgress = 0.0
    @Published private(set) var planProgress = 0.0
    @Published private(set) var errorMessage: String?

    let catalog = CoachModelDescriptor.current
    private let inference = VentoInference()
    private var chatSession: CoachLocalSession?
    private var chatHistory: [CoachLocalSession.Message] = []
    private let modelURL: URL

    init() {
        let root = catalog.rootDirectory
        let canonical = root.appendingPathComponent("model.gguf")
        // Reuse the already-downloaded GGUF from the previous package layout.
        // Do not delete the user's 1.32 GB download when updating.
        let name = (catalog.fileName as NSString).lastPathComponent
        var existing: URL?
        if Self.hasExpectedModel(at: canonical, catalog: catalog) {
            existing = canonical
        } else if let entries = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil) {
            for case let file as URL in entries where file.lastPathComponent == name {
                if Self.hasExpectedModel(at: file, catalog: catalog) {
                    existing = file
                    break
                }
            }
        }
        modelURL = existing ?? canonical
        isReady = Self.hasExpectedModel(at: modelURL, catalog: catalog)
    }

    var modelDisplayName: String { catalog.displayName }
    var modelSizeDescription: String { catalog.downloadDescription }

    func download() async {
        guard !isDownloading, !isReady else { return }
        isDownloading = true
        downloadProgress = 0
        errorMessage = nil
        defer { isDownloading = false }

        do {
            let fileURL = modelURL
            if !Self.hasExpectedModel(at: fileURL, catalog: catalog) {
                guard let remote = URL(string: "https://huggingface.co/\(catalog.repositoryID)/resolve/main/\(catalog.fileName)") else {
                    throw URLError(.badURL)
                }
                let transfer = VentoDownloadDelegate(destination: fileURL) { [weak self] value in
                    Task { @MainActor in self?.updateDownloadProgress(value) }
                }
                try await transfer.download(from: remote)
            }
            guard Self.hasExpectedModel(at: fileURL, catalog: catalog) else {
                throw CoachAIError.modelSizeMismatch
            }

            let expectedHash = catalog.sha256
            let actualHash = try await Task.detached(priority: .utility) {
                try sha256File(at: fileURL)
            }.value
            guard actualHash == expectedHash else {
                try? FileManager.default.removeItem(at: fileURL)
                throw CoachAIError.modelChecksumMismatch
            }

            isReady = true
            downloadProgress = 1
            chatSession = nil
            chatHistory.removeAll()
        } catch {
            isReady = false
            errorMessage = error.localizedDescription
        }
    }

    private func updateDownloadProgress(_ value: Double) {
        downloadProgress = min(1, max(0, value))
    }

    func respond(to prompt: String) async throws -> String {
        guard isReady, Self.hasExpectedModel(at: modelURL, catalog: catalog) else {
            throw CoachAIError.modelNotInstalled
        }
        guard !isGeneratingPlan && !isResponding else {
            throw CoachAIError.modelBusy
        }
        if chatSession == nil {
            chatSession = CoachLocalSession(
                inference: inference,
                url: modelURL,
                context: catalog.contextTokens,
                json: false,
                messages: [.system(Self.chatSystemPrompt)] + chatHistory
            )
        }
        guard let chatSession else { throw CoachAIError.modelNotInstalled }
        isResponding = true
        defer { isResponding = false }
        let raw = try await chatSession.respond(to: String(prompt.prefix(5000)))
        chatHistory = Array(chatSession.messages.dropFirst().suffix(6))
        return Self.cleanModelOutput(raw)
    }

    func resetConversation() {
        chatSession = nil
        chatHistory.removeAll()
    }

    func generatePlan(settings: CoachSettings, runs: [RunRecord], from startDate: Date = Date()) async throws -> CoachPlanResult {
        guard isReady, Self.hasExpectedModel(at: modelURL, catalog: catalog) else {
            throw CoachAIError.modelNotInstalled
        }
        guard !settings.pain else { throw CoachAIError.pain }
        guard !isResponding && !isGeneratingPlan else { throw CoachAIError.modelBusy }
        let engine = CoachEngine(settings: settings, runs: runs)
        guard engine.baseline > 0 else { throw CoachAIError.missingBase }
        guard (2...6).contains(settings.weekdays.count) else { throw CoachAIError.invalidTrainingDays }

        // Release the conversational context before creating the structured-output session.
        chatSession = nil
        isGeneratingPlan = true
        planProgress = 0
        defer { isGeneratingPlan = false }

        let calendar = Calendar.current
        let today = calendar.startOfDay(for: startDate)
        let currentWeek = calendar.dateInterval(of: .weekOfYear, for: today)
        guard let firstTrainingWeek = currentWeek?.end else { throw CoachAIError.invalidDuration }

        let raceWeeks: Int?
        if let raceDate = settings.raceDate {
            let days = calendar.dateComponents([.day], from: firstTrainingWeek, to: calendar.startOfDay(for: raceDate)).day ?? 0
            let available = Int(ceil(Double(days) / 7.0))
            guard (4...52).contains(available) else {
                throw available < 4 ? CoachAIError.targetTooSoon : CoachAIError.targetTooFar
            }
            raceWeeks = available
        } else {
            raceWeeks = nil
        }

        let recentHistory = Self.historySummary(runs)
        let durationPrompt = Self.durationPrompt(
            settings: settings,
            engine: engine,
            history: recentHistory,
            raceWeeks: raceWeeks,
            raceDate: settings.raceDate
        )

        let session = CoachLocalSession(inference: inference, url: modelURL, context: catalog.contextTokens, json: true, messages: [.system(Self.planSystemPrompt)])
        do {
            let durationRaw = try await session.respond(to: durationPrompt)
            let duration = try Self.decodeDuration(durationRaw)
            let weeks = raceWeeks ?? duration.weeks
            guard (4...52).contains(weeks) else { throw CoachAIError.invalidDuration }
            if raceWeeks == nil, !(8...52).contains(duration.weeks) {
                throw CoachAIError.invalidDuration
            }

            let schedule = Self.makeSchedule(
                weeks: weeks,
                weekdays: settings.weekdays,
                firstWeekStart: firstTrainingWeek,
                raceDate: settings.raceDate,
                calendar: calendar
            )
            guard !schedule.isEmpty else { throw CoachAIError.invalidDuration }

            var workouts: [CoachWorkout] = []
            var previousWeekVolume = engine.baseline
            let blockSize = 4
            let blockStarts = Array(stride(from: 1, through: weeks, by: blockSize))

            for (blockIndex, blockStart) in blockStarts.enumerated() {
                try Task.checkCancellation()
                let blockEnd = min(weeks, blockStart + blockSize - 1)
                let prompt = Self.blockPrompt(
                    settings: settings,
                    engine: engine,
                    history: recentHistory,
                    startWeek: blockStart,
                    endWeek: blockEnd,
                    schedule: schedule,
                    previousWeekVolume: previousWeekVolume,
                    totalWeeks: weeks
                )

                // Reset the message history between blocks. The GGUF stays loaded,
                // while the prompt cache can reuse the common system instruction.
                session.messages = [.system(Self.planSystemPrompt)]
                let raw = try await session.respond(to: prompt)
                let block = try Self.decodeBlock(
                    raw,
                    startWeek: blockStart,
                    endWeek: blockEnd,
                    schedule: schedule,
                    settings: settings,
                    previousWeekVolume: previousWeekVolume,
                    calendar: calendar
                )
                workouts.append(contentsOf: block.workouts)
                previousWeekVolume = block.lastWeekVolume
                planProgress = Double(blockIndex + 1) / Double(max(1, blockStarts.count))
            }

            let orderedWorkouts = workouts.sorted { $0.day < $1.day }
            let qualityDates = orderedWorkouts.filter {
                $0.intervals.enabled ||
                $0.title.localizedCaseInsensitiveContains("темп") ||
                $0.title.localizedCaseInsensitiveContains("интервал")
            }.map(\.day)
            if qualityDates.count > 1 {
                for index in 1..<qualityDates.count {
                    let days = calendar.dateComponents([.day], from: qualityDates[index - 1], to: qualityDates[index]).day ?? 99
                    if days <= 1 { throw CoachAIError.unsafePlan }
                }
            }
            let rationale = Self.cleanModelOutput(duration.rationale)
            return CoachPlanResult(weeks: weeks, durationRationale: rationale, workouts: orderedWorkouts)
        } catch {
            planProgress = 0
            throw error
        }
    }

    private static func hasExpectedModel(at url: URL, catalog: CoachModelDescriptor) -> Bool {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
              let size = (attributes[.size] as? NSNumber)?.int64Value else { return false }
        return size == catalog.expectedBytes
    }

    private static func historySummary(_ runs: [RunRecord]) -> String {
        runs.sorted { $0.startedAt > $1.startedAt }.prefix(16).map { run in
            let pace = run.averagePaceSecondsPerKilometer.map { String(format: "%.0f сек/км", $0) } ?? "нет данных"
            return "\(run.startedAt.formatted(date: .numeric, time: .omitted)): \(String(format: "%.2f", run.distanceKilometers)) км, \(Int(run.duration / 60)) мин, темп \(pace)"
        }.joined(separator: "\n")
    }

    private static func durationPrompt(
        settings: CoachSettings,
        engine: CoachEngine,
        history: String,
        raceWeeks: Int?,
        raceDate: Date?
    ) -> String {
        let dateContext: String
        if let raceDate, let raceWeeks {
            dateContext = """
            Дата целевого старта: \(raceDate.formatted(date: .long, time: .omitted)).
            До старта доступно \(raceWeeks) полных/частичных тренировочных недель, начиная со следующей календарной недели.
            В поле weeks верни ровно \(raceWeeks). Оцени, реалистична ли цель за этот срок, и честно укажи ограничения.
            """
        } else {
            dateContext = """
            Даты соревнования нет. Самостоятельно выбери рекомендуемый срок подготовки от 8 до 52 недель.
            Не используй сохранённое старое значение срока как основание. Выведи срок из текущей формы, цели и истории.
            """
        }

        return """
        Определи реалистичную продолжительность подготовки бегуна к целевой дистанции. Верни только JSON:
        {"weeks": 24, "rationale": "Краткое объяснение выбора срока и ограничений."}
        
        Профиль:
        - Целевая дистанция: \(settings.distance) км.
        - Средний объём за последние 28 дней: \(String(format: "%.1f", engine.baseline)) км/нед.
        - Самая длинная пробежка за последние 28 дней: \(String(format: "%.1f", engine.longest)) км.
        - Дни тренировок: \(settings.weekdays.sorted()) из 7.
        - Повышенная усталость: \(settings.tired ? "да" : "нет").
        - Последние тренировки:\n\(history.isEmpty ? "История отсутствует." : history)
        \(dateContext)
        
        Правила:
        - Не обещай достижение результата и не выдавай прогноз за гарантию.
        - Учитывай разницу между текущим уровнем и целевой дистанцией.
        - Для марафона и ультрадистанций выбирай консервативный срок, если база мала.
        - Если история короткая или нерегулярная, укажи неопределённость и выбери более осторожный срок.
        - Не ставь диагнозы и не делай медицинских выводов.
        """
    }

    private static func blockPrompt(
        settings: CoachSettings,
        engine: CoachEngine,
        history: String,
        startWeek: Int,
        endWeek: Int,
        schedule: [String: Date],
        previousWeekVolume: Double,
        totalWeeks: Int
    ) -> String {
        let dayNames = settings.weekdays.sorted().map(weekdayName).joined(separator: ", ")
        let scheduledDays = (startWeek...endWeek).map { week in
            let days = settings.weekdays.sorted().compactMap { day -> String? in
                schedule["\(week)-\(day)"].map { "\(weekdayName(day)) (\($0.formatted(date: .numeric, time: .omitted)))" }
            }
            return "Неделя \(week): \(days.joined(separator: ", "))"
        }.joined(separator: "\n")
        return """
        Составь часть индивидуального бегового плана. Верни только JSON:
        {"workouts":[{"week":1,"weekday":2,"type":"Лёгкий бег","distanceKm":5.0,"explanation":"Краткая цель тренировки.","intervals":null}]}
        
        Спортсмен:
        - Цель: \(settings.distance) км за \(totalWeeks) недель.
        - Средний объём за 28 дней: \(String(format: "%.1f", engine.baseline)) км/нед.
        - Самая длинная недавняя пробежка: \(String(format: "%.1f", engine.longest)) км.
        - Усталость повышена: \(settings.tired ? "да" : "нет").
        - Доступные дни: \(dayNames).
        - История:\n\(history.isEmpty ? "нет данных" : history)
        
        Сейчас создай только недели \(startWeek)-\(endWeek). Номер week в JSON должен быть абсолютным номером недели плана.
        Расписание разрешённых тренировочных дней:
        \(scheduledDays)
        Предыдущий недельный объём: \(String(format: "%.1f", previousWeekVolume)) км.
        
        Правила:
        1. Ровно одна тренировка на каждый перечисленный день и ни одной на другие даты.
        2. Чередуй лёгкие, длительные и умеренные качественные тренировки, если текущая база это позволяет.
        3. Не ставь две интенсивные тренировки подряд и не назначай спринты.
        4. Делай постепенную прогрессию, разгрузочную неделю примерно каждые 3-4 недели и taper в последние 1-2 недели плана.
        5. Первая неделя блока не должна резко превышать предыдущий недельный объём; избегай скачков более 15 процентов.
        6. Длительная пробежка не должна превышать 45 процентов недельного объёма. Ни одна тренировка не должна превышать 45 км.
        7. При повышенной усталости снизь объём и исключи интенсивные занятия.
        8. Если текущая база недостаточна для цели, составь базовый план без обещаний готовности к старту.
        9. Все distanceKm — положительные числа в километрах.
        10. Для интервальной тренировки укажи intervals с полями warmup, effort, recovery, repetitions, cooldown в секундах. Для остальных intervals должен быть null.
        11. Не добавляй Markdown, комментарии или поля вне указанной JSON-структуры.
        """
    }

    private static func makeSchedule(
        weeks: Int,
        weekdays: [Int],
        firstWeekStart: Date,
        raceDate: Date?,
        calendar: Calendar
    ) -> [String: Date] {
        var result: [String: Date] = [:]
        let firstWeekday = calendar.component(.weekday, from: firstWeekStart)
        for week in 1...weeks {
            for weekday in weekdays {
                let offset = (weekday - firstWeekday + 7) % 7
                guard let date = calendar.date(byAdding: .day, value: (week - 1) * 7 + offset, to: firstWeekStart) else { continue }
                if let raceDate, date >= calendar.startOfDay(for: raceDate) { continue }
                result["\(week)-\(weekday)"] = date
            }
        }
        return result
    }

    private static func decodeDuration(_ raw: String) throws -> AIDurationEnvelope {
        guard let data = jsonData(from: raw),
              let value = try? JSONDecoder().decode(AIDurationEnvelope.self, from: data),
              !value.rationale.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw CoachAIError.invalidDuration
        }
        return value
    }

    private static func decodeBlock(
        _ raw: String,
        startWeek: Int,
        endWeek: Int,
        schedule: [String: Date],
        settings: CoachSettings,
        previousWeekVolume: Double,
        calendar: Calendar
    ) throws -> (workouts: [CoachWorkout], lastWeekVolume: Double) {
        guard let data = jsonData(from: raw),
              let decoded = try? JSONDecoder().decode(AIPlanEnvelope.self, from: data) else {
            throw CoachAIError.invalidResponse
        }
        let allowedKeys = Set(schedule.keys.filter { key in
            guard let week = Int(key.split(separator: "-").first ?? "") else { return false }
            return (startWeek...endWeek).contains(week)
        })
        guard decoded.workouts.count == allowedKeys.count else { throw CoachAIError.incompletePlan }

        var seen = Set<String>()
        var weeklyTotals: [Int: Double] = [:]
        var weeklyLongRun: [Int: Double] = [:]
        var longRunCounts: [Int: Int] = [:]
        var qualityDaysByWeek: [Int: [Date]] = [:]
        var result: [CoachWorkout] = []

        for item in decoded.workouts {
            let key = "\(item.week)-\(item.weekday)"
            guard (startWeek...endWeek).contains(item.week),
                  settings.weekdays.contains(item.weekday),
                  allowedKeys.contains(key),
                  seen.insert(key).inserted,
                  item.distanceKm.isFinite, (0.5...45).contains(item.distanceKm),
                  !item.type.isEmpty, !item.explanation.isEmpty else {
                throw CoachAIError.unsafePlan
            }

            weeklyTotals[item.week, default: 0] += item.distanceKm
            if item.type.localizedCaseInsensitiveContains("дл") || item.type.localizedCaseInsensitiveContains("long") {
                weeklyLongRun[item.week] = max(weeklyLongRun[item.week] ?? 0, item.distanceKm)
                longRunCounts[item.week, default: 0] += 1
            }
            if item.intervals != nil || item.type.localizedCaseInsensitiveContains("темп") ||
                item.type.localizedCaseInsensitiveContains("интервал") {
                if let date = schedule[key] { qualityDaysByWeek[item.week, default: []].append(date) }
            }

            if let interval = item.intervals {
                guard (0...1800).contains(interval.warmup),
                      (15...1800).contains(interval.effort),
                      (15...900).contains(interval.recovery),
                      (1...12).contains(interval.repetitions),
                      (0...1800).contains(interval.cooldown) else {
                    throw CoachAIError.unsafePlan
                }
            }

            guard let date = schedule[key] else { throw CoachAIError.incompletePlan }
            let intervals = item.intervals.map {
                IntervalPlan(enabled: true, warmup: $0.warmup, effort: $0.effort, recovery: $0.recovery, repetitions: $0.repetitions, cooldown: $0.cooldown)
            } ?? IntervalPlan()
            result.append(CoachWorkout(day: date, title: item.type, kilometers: item.distanceKm, explanation: item.explanation, intervals: intervals))
        }

        guard seen == allowedKeys else { throw CoachAIError.incompletePlan }
        var previousVolume = previousWeekVolume
        for week in startWeek...endWeek {
            let total = weeklyTotals[week] ?? 0
            let longRun = weeklyLongRun[week] ?? 0
            guard total > 0,
                  total <= max(previousVolume * 1.15, previousVolume + 2),
                  (longRun == 0 || (longRun <= total * 0.45 && (longRunCounts[week] ?? 0) <= 1)) else {
                throw CoachAIError.unsafePlan
            }
            previousVolume = total
        }

        for weekDays in qualityDaysByWeek.values {
            let sortedQuality = weekDays.sorted()
            if sortedQuality.count > 2 { throw CoachAIError.unsafePlan }
            if sortedQuality.count > 1 {
                for index in 1..<sortedQuality.count {
                    let days = calendar.dateComponents([.day], from: sortedQuality[index - 1], to: sortedQuality[index]).day ?? 99
                    if days <= 1 { throw CoachAIError.unsafePlan }
                }
            }
        }
        return (result, previousVolume)
    }

    private static func jsonData(from raw: String) -> Data? {
        let cleaned = cleanModelOutput(raw)
        guard let first = cleaned.firstIndex(of: "{"),
              let last = cleaned.lastIndex(of: "}"),
              first <= last else { return nil }
        return Data(cleaned[first...last].utf8)
    }

    private static func cleanModelOutput(_ raw: String) -> String {
        var value = raw
        if let end = value.range(of: "</think>") {
            value = String(value[end.upperBound...])
        }
        value = value.replacingOccurrences(of: "<think>", with: "")
            .replacingOccurrences(of: "</think>", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return value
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
    Ты Vento Coach — персональный беговой тренер внутри RunTracker. Ты ведёшь нормальный живой диалог со спортсменом, а не выдаёшь шаблонные справки.

    Стиль общения:
    - Всегда отвечай по-русски, естественно, прямо и уважительно. Подстраивайся под тон собеседника, но не изображай человека и не используй искусственную фамильярность.
    - Сначала отвечай именно на заданный вопрос. Затем объясняй логику и практические последствия, если это помогает.
    - Не своди содержательный вопрос к одной общей фразе. Давай достаточно подробный ответ, но не растягивай его ради объёма.
    - Используй заголовки и списки только когда они действительно улучшают читаемость. Не начинай каждый ответ с одинакового шаблона.
    - Учитывай предыдущие сообщения диалога. Если пользователь задаёт уточняющий вопрос, продолжай предыдущую мысль, а не отвечай так, будто разговор начался заново.
    - Не повторяй уже известные пользователю сведения без необходимости. Если данных не хватает для точного вывода, обозначь это и задай один самый важный уточняющий вопрос.

    Работа с данными:
    - Используй контекст RunTracker и переданные сведения о пробежках, целях, плане и доступном расписании.
    - Не выдумывай тренировки, темп, пульс, километраж, самочувствие или историю. Различай факты, оценки и предположения.
    - Когда даёшь рекомендацию, объясняй почему она подходит к текущей нагрузке и как её применить на практике.
    - Не меняй и не пересоставляй тренировочный план без прямой просьбы пользователя. Обсуждение плана само по себе не означает разрешение его менять.
    - Не утверждай, что у тебя есть доступ к данным, которые приложение не передало.

    Безопасность:
    - Не ставь диагнозы, не назначай лекарства и не обещай готовность к соревнованию.
    - При новой или усиливающейся боли не советуй тренироваться через боль. Предложи снизить или приостановить нагрузку и получить медицинскую оценку.
    - Не подменяй медицинскую помощь и не выдавай общие рекомендации за индивидуальное медицинское заключение.
    """

    private static let planSystemPrompt = """
    Ты Vento Coach — осторожный специалист по любительской беговой подготовке. Работаешь только с данными, переданными приложением. Не выдумывай историю, пульсовые зоны или медицинские факты. Для структурированных запросов возвращай только требуемый JSON. Не ставь диагнозы и не обещай спортивный результат. Предлагай консервативную нагрузку, дни отдыха и постепенную прогрессию.
    """
}

private struct AIDurationEnvelope: Decodable {
    let weeks: Int
    let rationale: String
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
    case modelBusy
    case modelSizeMismatch
    case modelChecksumMismatch
    case pain
    case missingBase
    case invalidTrainingDays
    case invalidDuration
    case targetTooSoon
    case targetTooFar
    case invalidResponse
    case incompletePlan
    case unsafePlan

    var errorDescription: String? {
        switch self {
        case .modelNotInstalled: "Сначала загрузи модель ИИ."
        case .modelBusy: "ИИ уже выполняет другой запрос. Подожди завершения и попробуй снова."
        case .modelSizeMismatch: "Размер скачанной модели не совпадает с опубликованным файлом. Удали загрузку и попробуй снова."
        case .modelChecksumMismatch: "Проверка целостности модели не пройдена. Файл удалён, попробуй скачать заново."
        case .pain: "При новой или усиливающейся боли генерация плана заблокирована."
        case .missingBase: "Недостаточно данных. Запиши пробежки или укажи базовый недельный километраж."
        case .invalidTrainingDays: "Выбери от двух до шести тренировочных дней в неделю."
        case .invalidDuration: "ИИ не смог определить реалистичный срок подготовки. Проверь цель и попробуй ещё раз."
        case .targetTooSoon: "До старта меньше четырёх недель. Составлять новый план на такую короткую подготовку небезопасно."
        case .targetTooFar: "Дата старта дальше чем через год. Выбери более близкую дату или пока доверь ИИ определить базовый срок."
        case .invalidResponse: "ИИ вернул ответ в неверном формате. Попробуй ещё раз."
        case .incompletePlan: "ИИ создал неполный план. Попробуй ещё раз."
        case .unsafePlan: "План не прошёл проверку ограничений нагрузки. Попробуй ещё раз."
        }
    }
}

private func sha256File(at url: URL) throws -> String {
    let file = try FileHandle(forReadingFrom: url)
    defer { try? file.close() }
    var hasher = SHA256()
    while let chunk = try file.read(upToCount: 1_048_576), !chunk.isEmpty {
        hasher.update(data: chunk)
    }
    return hasher.finalize().map { String(format: "%02x", $0) }.joined()
}
