import Foundation
import Combine
import CryptoKit

@MainActor
final class CoachAIManager: ObservableObject {
    @Published private(set) var isReady = false
    @Published private(set) var isConnecting = false
    @Published private(set) var isGeneratingPlan = false
    @Published private(set) var isResponding = false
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

    func analyze(facts: String, question: String) async throws -> String {
        guard isReady, let key else { throw CoachAIError.modelNotInstalled }
        guard !isGeneratingPlan && !isResponding else { throw CoachAIError.modelBusy }
        isResponding = true
        defer { isResponding = false }
        let rules = """
        Ты анализируешь беговые данные. Ответь по-русски в 2–4 коротких предложениях без разметки.
        Используй только приведённые наблюдения. Не вычисляй новые числа. Не придумывай причины,
        маршрут, погоду, пульс, усталость или состояние здоровья. Не составляй план тренировок.
        Не делай вывод о физической форме по объёму или по двум забегам. Укажи, если данных мало.
        """
        let answer = try await OpenRouterClient.complete(key: key, model: selectedModel, messages: [
            CoachOnlineMessage(role: "system", content: rules),
            CoachOnlineMessage(role: "user", content: question + "\n" + facts)
        ], stream: false, maxTokens: 700, timeoutInterval: 35)
        let result = Self.cleanModelOutput(answer)
        guard !result.isEmpty else { throw CoachAIError.invalidResponse }
        return result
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
        let cleaned = Self.cleanModelOutput(answer)
        guard !cleaned.isEmpty else { throw CoachAIError.invalidResponse }
        return cleaned
    }

    func generatePlan(settings: CoachSettings, runs: [RunRecord], previousPlan: [CoachWorkout] = [],
                      memoryNotes: String = "", useOnline: Bool, from startDate: Date = Date()) async throws -> CoachPlanResult {
        guard !isResponding && !isGeneratingPlan else { throw CoachAIError.modelBusy }
        let calendar = Calendar.current
        let engine = CoachEngine(settings: settings, runs: runs, calendar: calendar, referenceDate: startDate)
        let today = calendar.startOfDay(for: startDate)
        let planner = try TrainingPlanner(settings: settings, baseline: engine.baseline, today: today, calendar: calendar)
        guard useOnline, isReady, let key else { return try planner.makePlan(strategy: nil) }
        isGeneratingPlan = true
        defer { isGeneratingPlan = false }
        let firstTrainingWeek = planner.start
        let raceWeeks = planner.raceWeeks

        let planned = previousPlan.filter {
            $0.day >= (calendar.date(byAdding: .day, value: -28, to: today) ?? today) &&
            $0.day < firstTrainingWeek
        }.suffix(18).map { workout in
            "\(workout.day.formatted(date: .numeric, time: .omitted)): \(workout.title), \(String(format: "%.1f", workout.kilometers)) км"
        }.joined(separator: "\n")
        let recentHistory = Self.historySummary(runs.filter { $0.startedAt <= startDate }) + "\nСведения спортсмена: " + String(memoryNotes.prefix(1500)) +
            (planned.isEmpty ? "" : "\nПредыдущий план на последние недели (план, не факт выполнения):\n" + planned + "\nСопоставь его с фактическими пробежками. Не компенсируй пропущенные тренировки резким ростом нагрузки.")

        let durationPrompt = Self.durationPrompt(
            settings: settings,
            engine: engine,
            history: recentHistory,
            raceWeeks: raceWeeks,
            raceDate: settings.raceDate
        )

        let alternate = selectedModel == CoachOnlineModel.automatic.id
            ? models.first(where: { $0.id.hasSuffix(":free") })?.id
            : CoachOnlineModel.automatic.id
        let candidates = [selectedModel] + (alternate.map { [$0] } ?? [])
        var failure = "ИИ не вернул корректную стратегию. "
        for model in candidates {
            try Task.checkCancellation()
            do {
                let text = try await OpenRouterClient.complete(
                    key: key, model: model,
                    messages: [.init(role: "system", content: Self.planSystemPrompt),
                               .init(role: "user", content: durationPrompt)],
                    stream: false, maxTokens: 1200, timeoutInterval: 25
                )
                try Task.checkCancellation()
                if let strategy = TrainingStrategy.decode(Self.cleanModelOutput(text), raceWeeks: raceWeeks) {
                    return try planner.makePlan(strategy: strategy)
                }
            } catch {
                try Task.checkCancellation()
                if let network = error as? URLError, network.code == .notConnectedToInternet {
                    failure = "Нет подключения. "
                    break
                }
                if let online = error as? CoachOnlineError, !online.retryable {
                    failure = online.message + " "
                    break
                }
                failure = "ИИ временно недоступен. "
            }
        }
        try Task.checkCancellation()
        return try planner.makePlan(strategy: nil, fallbackReason: failure)
    }

    private static func historySummary(_ runs: [RunRecord]) -> String {
        runs.sorted { $0.startedAt > $1.startedAt }.prefix(16).map { run in
            let pace = run.averagePaceSecondsPerKilometer.map { String(format: "%.0f сек/км", $0) } ?? "нет данных"
            return "\(run.startedAt.formatted(date: .numeric, time: .omitted)): \(String(format: "%.2f", run.distanceKilometers)) км, \(String(format: "%.0f", (run.duration / 60).rounded(.towardZero))) мин, темп \(pace)"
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
        {"weeks":24,"rationale":"Обоснование срока и структуры цикла на русском","growthPercent":3,"recoveryEvery":4,"intervals":false}
        Выбери рост объёма от 0 до 5 процентов, разгрузку каждые 3 или 4 недели и допустимость умеренных интервалов.
        При усталости или нехватке базы исключи интервалы. Даты и километраж вычислит приложение.
        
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

enum CoachAIError: LocalizedError {
    case modelNotInstalled
    case modelBusy
    case pain
    case missingBase
    case invalidTrainingDays
    case invalidDuration
    case targetTooSoon
    case targetTooFar
    case invalidResponse
    case incompletePlan
    case unsafePlan(String)

    var errorDescription: String? {
        switch self {
        case .modelNotInstalled: "Сначала подключи OpenRouter."
        case .modelBusy: "ИИ уже выполняет другой запрос. Подожди завершения и попробуй снова."
        case .pain: "При новой или усиливающейся боли генерация плана заблокирована."
        case .missingBase: "Недостаточно данных. Запиши пробежки или укажи базовый недельный километраж."
        case .invalidTrainingDays: "Выбери от двух до шести тренировочных дней в неделю."
        case .invalidDuration: "ИИ не смог определить реалистичный срок подготовки. Проверь цель и попробуй ещё раз."
        case .targetTooSoon: "До старта меньше четырёх недель. Составлять новый план на такую короткую подготовку небезопасно."
        case .targetTooFar: "Дата старта дальше чем через год. Выбери более близкую дату или пока доверь ИИ определить базовый срок."
        case .invalidResponse: "ИИ вернул ответ в неверном формате. Попробуй ещё раз."
        case .incompletePlan: "ИИ создал неполный план. Попробуй ещё раз."
        case .unsafePlan(let reason): "ИИ предложил нагрузку, которую нельзя безопасно скорректировать: \(reason). Попробуй ещё раз или измени параметры подготовки."
        }
    }
}
