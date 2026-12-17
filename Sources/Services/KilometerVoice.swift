import AVFoundation
import Foundation

@MainActor
final class KilometerVoice: NSObject, AVSpeechSynthesizerDelegate {
    private let synthesizer = AVSpeechSynthesizer()
    private var audioActive = false

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    static func russianVoices() -> [AVSpeechSynthesisVoice] {
        AVSpeechSynthesisVoice.speechVoices()
            .filter { $0.language.hasPrefix("ru") }
            .sorted {
                if $0.quality != $1.quality { return $0.quality.rawValue > $1.quality.rawValue }
                return $0.name < $1.name
            }
    }

    static func resolve(_ id: String, in voices: [AVSpeechSynthesisVoice]) -> AVSpeechSynthesisVoice? {
        voices.first { $0.identifier == id }
            ?? voices.first { $0.gender == .male }
            ?? AVSpeechSynthesisVoice(language: "ru-RU")
            ?? voices.first
    }

    private func duration(_ seconds: Double) -> String {
        let formatter = DateComponentsFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "ru_RU")
        formatter.calendar = calendar
        formatter.allowedUnits = seconds >= 3600 ? [.hour, .minute, .second] : [.minute, .second]
        formatter.unitsStyle = .full
        formatter.zeroFormattingBehavior = .dropAll
        return formatter.string(from: max(1, seconds.rounded())) ?? "0 секунд"
    }

    private func kilometerUnit(_ value: Int) -> String {
        if (11...14).contains(value % 100) { return "километров" }
        switch value % 10 {
        case 1: return "километр"
        case 2...4: return "километра"
        default: return "километров"
        }
    }

    func announce(unit: Int, elapsed: Double) {
        guard unit > 0, UserDefaults.standard.object(forKey: "kilometerVoiceEnabled") as? Bool ?? true else { return }
        let text = announcement(unit: unit, elapsed: elapsed)
        if !text.isEmpty { speak(text) }
    }

    func announcement(unit: Int, elapsed: Double) -> String {
        let defaults = UserDefaults.standard
        let miles = RunUnits.current.miles
        let noun = miles ? kilometerUnit(unit).replacingOccurrences(of: "километров", with: "миль")
            .replacingOccurrences(of: "километра", with: "мили").replacingOccurrences(of: "километр", with: "миля") : kilometerUnit(unit)
        var parts: [String] = []
        if defaults.object(forKey: "sayDistance") as? Bool ?? true { parts.append("Дистанция: \(unit) \(noun).") }
        if defaults.object(forKey: "sayTime") as? Bool ?? true { parts.append("Время: \(duration(elapsed)).") }
        if defaults.object(forKey: "sayPace") as? Bool ?? true {
            parts.append("Средний темп: \(duration(elapsed / Double(unit))) на " + (miles ? "милю." : "километр."))
        }
        return parts.joined(separator: " ")
    }

    func event(_ text: String) {
        stop()
        guard UserDefaults.standard.object(forKey: "eventVoiceEnabled") as? Bool ?? true else { return }
        speak(text)
    }

    func interval(_ stage: IntervalPlan.Stage, warning: Bool = false) {
        guard UserDefaults.standard.object(forKey: "intervalVoiceEnabled") as? Bool ?? true else { return }
        let title = stage.title.components(separatedBy: "/").first ?? stage.title
        if warning {
            speak("Через десять секунд — " + title)
        } else {
            speak(stage.duration > 0 ? title + ". " + duration(Double(stage.duration)) : title)
        }
    }

    func finish(_ run: RunRecord) {
        let units = RunUnits.current
        let defaults = UserDefaults.standard
        var parts = ["Тренировка завершена."]
        if run.duration >= 1 && (defaults.object(forKey: "sayTime") as? Bool ?? true) {
            parts.append("Общее время — \(duration(run.duration)).")
        }
        if defaults.object(forKey: "sayDistance") as? Bool ?? true {
            let formatter = MeasurementFormatter()
            formatter.locale = Locale(identifier: "ru_RU")
            formatter.unitOptions = .providedUnit
            formatter.unitStyle = .long
            formatter.numberFormatter.maximumFractionDigits = 2
            let length = Measurement(value: run.distanceMeters, unit: UnitLength.meters)
            let result = run.distanceMeters < 1000 && !units.miles ? length : length.converted(to: units.miles ? .miles : .kilometers)
            parts.append("Дистанция — \(formatter.string(from: result)).")
        }
        if let pace = units.pace(run.averagePaceSecondsPerKilometer), pace > 0,
           defaults.object(forKey: "sayPace") as? Bool ?? true {
            parts.append("Средний темп — \(duration(pace)) на " + (units.miles ? "милю." : "километр."))
        }
        event(parts.joined(separator: " "))
    }

    func speak(_ text: String) {
        guard UserDefaults.standard.object(forKey: "runSound") as? Bool ?? true else { return }
        let utterance = AVSpeechUtterance(string: text)
        let settings = UserDefaults.standard
        let preferred = settings.string(forKey: "runVoiceIdentifier") ?? ""
        utterance.voice = Self.resolve(preferred, in: Self.russianVoices())
        let speed = settings.object(forKey: "runVoiceSpeed") as? Double ?? 1
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * Float(min(1.2, max(0.8, speed)))
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .voicePrompt, options: [.duckOthers, .interruptSpokenAudioAndMixWithOthers])
            try AVAudioSession.sharedInstance().setActive(true)
            audioActive = true
        } catch { }
        synthesizer.speak(utterance)
    }

    func stop() {
        synthesizer.stopSpeaking(at: .immediate)
        releaseAudio()
    }

    private func releaseAudio() {
        guard audioActive, !synthesizer.isSpeaking else { return }
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        audioActive = false
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor [weak self] in self?.releaseAudio() }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        Task { @MainActor [weak self] in self?.releaseAudio() }
    }
}
