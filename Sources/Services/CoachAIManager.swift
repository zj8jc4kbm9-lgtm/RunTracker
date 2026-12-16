import Foundation
import Combine
import CryptoKit

@MainActor
final class CoachAIManager: ObservableObject {
    @Published private(set) var isReady = false
    @Published private(set) var isConnecting = false
    @Published private(set) var isGeneratingPlan = false
    @Published private(set) var isResponding = false
    @Published private(set) var planProgress = 0.0
    @Published private(set) var errorMessage: String?
    @Published private(set) var models: [CoachOnlineModel] = [.automatic]
    @Published private(set) var selectedModel = CoachOnlineModel.automatic.id
    @Published private(set) var authorizationPending = false

    private var key: String?
    private var verifier: String?

    init() {
        key = CoachKeychain.read()
        isReady = key != nil && UserDefaults.standard.bool(forKey: "coachOnlineConsent")
        let stored = UserDefaults.standard.string(forKey: "coachOnlineModel") ?? CoachOnlineModel.automatic.id
        if stored.hasSuffix(":free") || stored == CoachOnlineModel.automatic.id { selectedModel = stored }
        // The GGUF was downloaded separately by previous app versions.
        if let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first {
            let legacy = root.appendingPathComponent("RunTrackerModels", isDirectory: true)
            if FileManager.default.fileExists(atPath: legacy.path) { try? FileManager.default.removeItem(at: legacy) }
        }
    }

    var modelDisplayName: String {
        models.first(where: { $0.id == selectedModel })?.name ?? selectedModel
    }

    func beginAuthorization() -> URL? {
        do {
            let auth = try OpenRouterClient.authorization()
            verifier = auth.verifier
            authorizationPending = true
            errorMessage = nil
            return auth.url
        } catch { errorMessage = error.localizedDescription; return nil }
    }

    func connect(code: String) async {
        guard !isConnecting, let verifier else { return }
        let clean = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        isConnecting = true
        errorMessage = nil
        defer { isConnecting = false }
        do {
            let newKey = try await OpenRouterClient.exchange(code: clean, verifier: verifier)
            try CoachKeychain.write(newKey)
            key = newKey
            UserDefaults.standard.set(true, forKey: "coachOnlineConsent")
            isReady = true
            authorizationPending = false
            self.verifier = nil
            await refreshModels()
        } catch { errorMessage = error.localizedDescription }
    }

    func disconnect() {
        guard !isResponding && !isGeneratingPlan else { return }
        CoachKeychain.remove()
        key = nil
        verifier = nil
        authorizationPending = false
        isReady = false
        errorMessage = nil
        UserDefaults.standard.removeObject(forKey: "coachOnlineConsent")
    }

    func refreshModels() async {
        do {
            let available = try await OpenRouterClient.models()
            models = available
            if !available.contains(where: { $0.id == selectedModel }) { selectModel(CoachOnlineModel.automatic.id) }
        } catch { errorMessage = "Не удалось обновить список моделей. Можно попробовать автовыбор." }
    }

    func selectModel(_ model: String) {
        guard !isResponding && !isGeneratingPlan, models.contains(where: { $0.id == model }) else { return }
        selectedModel = model
        UserDefaults.standard.set(model, forKey: "coachOnlineModel")
    }

    func respond(to prompt: String, history: [CoachOnlineMessage],
                 onText: ((String) -> Void)? = nil) async throws -> String {
        guard isReady, let key else { throw CoachAIError.modelNotInstalled }
        guard !isGeneratingPlan && !isResponding else { throw CoachAIError.modelBusy }
        isResponding = true
        defer { isResponding = false }
        let context = [CoachOnlineMessage(role: "system", content: Self.chatSystemPrompt)]
            + Array(history.suffix(24))
            + [CoachOnlineMessage(role: "user", content: String(prompt.prefix(16000)))]
        let answer = try await OpenRouterClient.complete(key: key, model: selectedModel, messages: context,
                                                         stream: true, maxTokens: 3000, onText: onText)
        return Self.cleanModelOutput(answer)
    }

    func resetConversation() {}

    private func planModelCandidates(preferred: String) -> [String] {
        var candidates: [String] = []
        let freeModels = models.filter { $0.id.hasSuffix(":free") }.map(\.id)
        for candidate in [preferred, CoachOnlineModel.automatic.id] + freeModels {
            if !candidates.contains(candidate) {
                candidates.append(candidate)
            }
        }
        return Array(candidates.prefix(3))
    }

    private func planRequest<Value>(
        _ prompt: String,
        key: String,
        candidates: [String],
        deadline: Date,
        validate: (String) throws -> Value
    ) async throws -> (value: Value, model: String) {
        var failures: [String] = []
        for candidate in candidates {
            try Task.checkCancellation()
            guard Date() < deadline else { throw CoachAIError.planTimedOut }
            do {
                let raw = try await OpenRouterClient.complete(
                    key: key,
                    model: candidate,
                    messages: [.init(role: "system", content: Self.planSystemPrompt),
                               .init(role: "user", content: prompt)],
                    stream: false,
                    maxTokens: 6000,
                    timeoutInterval: 35
                )
                let value = try validate(raw)
                return (value, candidate)
            } catch {
                if error is CancellationError { throw error }
                failures.append("\(candidate): \(error.localizedDescription)")
            }
        }
        throw CoachOnlineError(message: "Не удалось получить корректный ответ от доступных бесплатных моделей. Проверь подключение или выбери другую модель в настройках ИИ-тренера. Подробности: " + failures.joined(separator: " | "))
    }

    func generatePlan(settings: CoachSettings, runs: [RunRecord], previousPlan: [CoachWorkout] = [], memoryNotes: String = "", from startDate: Date = Date()) async throws -> CoachPlanResult {
        guard isReady, let key else { throw CoachAIError.modelNotInstalled }
        let model = selectedModel
        guard !settings.pain else { throw CoachAIError.pain }
        guard !isResponding && !isGeneratingPlan else { throw CoachAIError.modelBusy }
        let engine = CoachEngine(settings: settings, runs: runs)
        guard engine.baseline > 0 else { throw CoachAIError.missingBase }
        guard (2...6).contains(settings.weekdays.count) else { throw CoachAIError.invalidTrainingDays }

        // Refresh the free-model pool before generation so fallback is available
        // even when the coach screen was restored from a suspended app session.
        if models.count < 3 {
            await refreshModels()
        }

        isGeneratingPlan = true
        planProgress = 0
        defer { isGeneratingPlan = false }

        let deadline = Date().addingTimeInterval(12 * 60)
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

        let planned = previousPlan.filter {
            $0.day >= (calendar.date(byAdding: .day, value: -28, to: today) ?? today) &&
            $0.day < firstTrainingWeek
        }.suffix(18).map { workout in
            "\(workout.day.formatted(date: .numeric, time: .omitted)): \(workout.title), \(String(format: "%.1f", workout.kilometers)) км"
        }.joined(separator: "\n")
        let recentHistory = Self.historySummary(runs) + "\nСведения спортсмена: " + String(memoryNotes.prefix(1500)) +
            (planned.isEmpty ? "" : "\nПредыдущий план на последние недели (план, не факт выполнения):\n" + planned + "\nСопоставь его с фактическими пробежками. Не компенсируй пропущенные тренировки резким ростом нагрузки.")

        let durationPrompt = Self.durationPrompt(
            settings: settings,
            engine: engine,
            history: recentHistory,
            raceWeeks: raceWeeks,
            raceDate: settings.raceDate
        )

        do {
            guard Date() < deadline else { throw CoachAIError.planTimedOut }
            var activeModel = model
            let durationResponse = try await planRequest(
                durationPrompt,
                key: key,
                candidates: planModelCandidates(preferred: activeModel),
                deadline: deadline,
                validate: { try Self.decodeDuration($0) }
            )
            let duration = durationResponse.value
            activeModel = durationResponse.model
            guard Date() < deadline else { throw CoachAIError.planTimedOut }
            planProgress = 0.05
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
            let blockSize = 6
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

                guard Date() < deadline else { throw CoachAIError.planTimedOut }
                let blockResponse = try await planRequest(
                    prompt,
                    key: key,
                    candidates: planModelCandidates(preferred: activeModel),
                    deadline: deadline,
                    validate: { raw in
                        try Self.decodeBlock(
                            raw,
                            startWeek: blockStart,
                            endWeek: blockEnd,
                            schedule: schedule,
                            settings: settings,
                            previousWeekVolume: previousWeekVolume,
                            calendar: calendar
                        )
                    }
                )
                let block = blockResponse.value
                activeModel = blockResponse.model
                guard Date() < deadline else { throw CoachAIError.planTimedOut }
                workouts.append(contentsOf: block.workouts)
                previousWeekVolume = block.lastWeekVolume
                planProgress = 0.05 + 0.95 * Double(blockIndex + 1) / Double(max(1, blockStarts.count))
            }

            var orderedWorkouts = workouts.sorted { $0.day < $1.day }
            var lastQualityDate: Date?
            for index in orderedWorkouts.indices {
                let workout = orderedWorkouts[index]
                let isQuality = workout.intervals.enabled ||
                    workout.title.localizedCaseInsensitiveContains("темп") ||
                    workout.title.localizedCaseInsensitiveContains("интервал")
                guard isQuality else { continue }
                if let previous = lastQualityDate,
                   (calendar.dateComponents([.day], from: previous, to: workout.day).day ?? 99) <= 1 {
                    orderedWorkouts[index].title = "Лёгкий бег"
                    orderedWorkouts[index].intervals = IntervalPlan()
                    orderedWorkouts[index].explanation += " Качественная часть автоматически заменена лёгким бегом, чтобы сохранить восстановление между нагрузками."
                } else {
                    lastQualityDate = workout.day
                }
            }
            let rationale = Self.cleanModelOutput(duration.rationale)
            return CoachPlanResult(weeks: weeks, durationRationale: rationale, workouts: orderedWorkouts)
        } catch {
            planProgress = 0
            throw error
        }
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

    private static func downgradeToEasy(_ index: Int, items: inout [AIWorkout], reason: String) {
        items[index].type = "Лёгкий бег"
        items[index].intervals = nil
        items[index].explanation += " \(reason)"
    }

    private static func isLongRun(_ item: AIWorkout) -> Bool {
        item.type.localizedCaseInsensitiveContains("дл") ||
        item.type.localizedCaseInsensitiveContains("long")
    }

    private static func isQualityRun(_ item: AIWorkout) -> Bool {
        item.intervals != nil ||
        item.type.localizedCaseInsensitiveContains("темп") ||
        item.type.localizedCaseInsensitiveContains("интервал")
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
        var items = decoded.workouts
        for index in items.indices {
            let item = items[index]
            let key = "\(item.week)-\(item.weekday)"
            guard (startWeek...endWeek).contains(item.week),
                  settings.weekdays.contains(item.weekday),
                  allowedKeys.contains(key),
                  seen.insert(key).inserted,
                  item.distanceKm.isFinite, (0.5...45).contains(item.distanceKm),
                  !item.type.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  !item.explanation.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw CoachAIError.unsafePlan("проверь, что у каждой тренировки есть допустимый день, дистанция от 0,5 до 45 км и описание")
            }

            if let interval = item.intervals {
                let valid = (0...1800).contains(interval.warmup) &&
                    (15...1800).contains(interval.effort) &&
                    (15...900).contains(interval.recovery) &&
                    (1...12).contains(interval.repetitions) &&
                    (0...1800).contains(interval.cooldown)
                if !valid {
                    downgradeToEasy(index, items: &items, reason: "Интервальная часть исключена: её параметры не прошли проверку.")
                }
            }
        }
        guard seen == allowedKeys else { throw CoachAIError.incompletePlan }

        var previousVolume = previousWeekVolume
        for week in startWeek...endWeek {
            let indices = items.indices.filter { items[$0].week == week }
            guard !indices.isEmpty else { throw CoachAIError.incompletePlan }

            // Keep at most one long run in a week. Other runs remain on their
            // scheduled days but become easy sessions.
            let longIndices = indices.filter { isLongRun(items[$0]) }
            if longIndices.count > 1 {
                let keep = longIndices.max { items[$0].distanceKm < items[$1].distanceKm }!
                for index in longIndices where index != keep {
                    downgradeToEasy(index, items: &items, reason: "Вторая длительная заменена лёгкой тренировкой.")
                }
            }

            // Correct an over-ambitious weekly total proportionally instead
            // of rejecting the whole plan. The cap remains the same as the
            // prompt: +15% or +2 km, whichever is more permissive.
            let total = indices.reduce(0.0) { $0 + items[$1].distanceKm }
            let maximumVolume = max(previousVolume * 1.15, previousVolume + 2)
            if total > maximumVolume {
                let scale = maximumVolume / total
                for index in indices {
                    items[index].distanceKm = max(0.5, items[index].distanceKm * scale)
                    items[index].explanation += " Дистанция скорректирована приложением для постепенного увеличения недельной нагрузки."
                }
                let adjustedTotal = indices.reduce(0.0) { $0 + items[$1].distanceKm }
                guard adjustedTotal <= maximumVolume + 0.01 else {
                    throw CoachAIError.unsafePlan("даже минимальные дистанции всех назначенных тренировок превышают допустимый недельный объём")
                }
            }

            // A long run may account for no more than 45% of weekly volume.
            if let longIndex = indices.first(where: { isLongRun(items[$0]) }) {
                let weekTotal = indices.reduce(0.0) { $0 + items[$1].distanceKm }
                let otherRuns = weekTotal - items[longIndex].distanceKm
                let maximumLongRun = otherRuns * 0.45 / 0.55
                if items[longIndex].distanceKm > maximumLongRun {
                    guard maximumLongRun >= 0.5 else {
                        throw CoachAIError.unsafePlan("недостаточно лёгкого объёма, чтобы безопасно включить длительную тренировку")
                    }
                    items[longIndex].distanceKm = maximumLongRun
                    items[longIndex].explanation += " Длительная дистанция уменьшена приложением, чтобы не превышать 45% недельного объёма."
                }
            }

            // Limit quality sessions to two per week and never place them
            // on consecutive days. Excess sessions are downgraded to easy.
            let qualityIndices = indices.filter { isQualityRun(items[$0]) }.sorted {
                let lhs = schedule["\(items[$0].week)-\(items[$0].weekday)"] ?? .distantPast
                let rhs = schedule["\(items[$1].week)-\(items[$1].weekday)"] ?? .distantPast
                return lhs < rhs
            }
            var acceptedQualityDates: [Date] = []
            for index in qualityIndices {
                guard let date = schedule["\(items[index].week)-\(items[index].weekday)"] else { continue }
                let tooMany = acceptedQualityDates.count >= 2
                let tooClose = acceptedQualityDates.last.map {
                    (calendar.dateComponents([.day], from: $0, to: date).day ?? 99) <= 1
                } ?? false
                if tooMany || tooClose {
                    downgradeToEasy(index, items: &items, reason: "Интенсивная часть заменена лёгким бегом для достаточного восстановления.")
                } else {
                    acceptedQualityDates.append(date)
                }
            }

            previousVolume = indices.reduce(0.0) { $0 + items[$1].distanceKm }
            guard previousVolume > 0 else {
                throw CoachAIError.unsafePlan("недельный объём должен быть больше нуля")
            }
        }

        let workouts = items.compactMap { item -> CoachWorkout? in
            guard let date = schedule["\(item.week)-\(item.weekday)"] else { return nil }
            let interval = item.intervals
            let intervals = interval.map {
                IntervalPlan(enabled: true, warmup: $0.warmup, effort: $0.effort, recovery: $0.recovery, repetitions: $0.repetitions, cooldown: $0.cooldown)
            } ?? IntervalPlan()
            return CoachWorkout(day: date, title: item.type, kilometers: item.distanceKm, explanation: item.explanation, intervals: intervals)
        }
        return (workouts, previousVolume)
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
    Ты RunTracker Coach — персональный беговой тренер внутри RunTracker. Ты ведёшь нормальный живой диалог со спортсменом, а не выдаёшь шаблонные справки.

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
    Ты RunTracker Coach — осторожный специалист по любительской беговой подготовке. Работаешь только с данными, переданными приложением. Не выдумывай историю, пульсовые зоны или медицинские факты. Для структурированных запросов возвращай только требуемый JSON. Не ставь диагнозы и не обещай спортивный результат. Предлагай консервативную нагрузку, дни отдыха и постепенную прогрессию.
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
    var week: Int
    var weekday: Int
    var type: String
    var distanceKm: Double
    var explanation: String
    var intervals: AIInterval?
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
    case unsafePlan(String)
    case planTimedOut

    var errorDescription: String? {
        switch self {
        case .modelNotInstalled: "Сначала подключи OpenRouter."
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
        case .unsafePlan(let reason): "ИИ предложил нагрузку, которую нельзя безопасно скорректировать: \(reason). Попробуй ещё раз или измени параметры подготовки."
        case .planTimedOut: "Составление плана заняло слишком много времени. Проверь интернет или выбери другую бесплатную модель и попробуй снова."
        }
    }
}

