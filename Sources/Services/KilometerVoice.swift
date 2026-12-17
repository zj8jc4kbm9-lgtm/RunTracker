import AVFoundation
import Foundation

@MainActor
final class KilometerVoice: NSObject, AVSpeechSynthesizerDelegate, AVAudioPlayerDelegate {
    private var player: AVAudioPlayer?
    private var queue: [AVAudioPlayer] = []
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

    static func isMale(_ voice: AVSpeechSynthesisVoice) -> Bool {
        if voice.gender == .male { return true }
        guard voice.gender == .unspecified else { return false }
        let name = voice.name.lowercased().split(separator: " ").first
        return name == "юрий" || name == "yuri"
    }

    static func resolve(_ id: String, in voices: [AVSpeechSynthesisVoice]) -> AVSpeechSynthesisVoice? {
        voices.first { $0.identifier == id }
            ?? voices.first { isMale($0) }
            ?? AVSpeechSynthesisVoice(language: "ru-RU")
            ?? voices.first
    }

    private func duration(_ seconds: Double) -> String {
        let total = max(1, Int(seconds.rounded()))
        let fields = [(total / 3600, ["час", "часа", "часов"]),
                      (total / 60 % 60, ["минута", "минуты", "минут"]),
                      (total % 60, ["секунда", "секунды", "секунд"])]
        return fields.filter { $0.0 > 0 }.map { "\($0.0) \(RunVoiceBank.form($0.0, $0.1))" }.joined(separator: " ")
    }

    func announce(unit: Int, elapsed: Double) {
        guard unit > 0, UserDefaults.standard.object(forKey: "kilometerVoiceEnabled") as? Bool ?? true else { return }
        let text = announcement(unit: unit, elapsed: elapsed)
        if !text.isEmpty { speak(text) }
    }

    func announcement(unit: Int, elapsed: Double) -> String {
        let defaults = UserDefaults.standard
        let miles = RunUnits.current.miles
        let noun = RunVoiceBank.form(unit, miles ? ["миля", "мили", "миль"] : ["километр", "километра", "километров"])
        var parts: [String] = []
        if defaults.object(forKey: "sayDistance") as? Bool ?? true { parts.append("Дистанция: \(unit) \(noun).") }
        if defaults.object(forKey: "sayTime") as? Bool ?? true { parts.append("Время: \(duration(elapsed)).") }
        if defaults.object(forKey: "sayPace") as? Bool ?? true {
            parts.append("Средний темп: \(duration(elapsed / Double(unit))) на " + (miles ? "милю." : "километр."))
        }
        return parts.joined(separator: " ")
    }

    func event(_ text: String) {
        guard UserDefaults.standard.object(forKey: "eventVoiceEnabled") as? Bool ?? true else { return }
        stop()
        speak(text)
    }

    func interval(_ stage: IntervalPlan.Stage, warning: Bool = false) {
        guard UserDefaults.standard.object(forKey: "intervalVoiceEnabled") as? Bool ?? true else { return }
        let title = stage.title.components(separatedBy: "/").first ?? stage.title
        if warning {
            speak("Через десять секунд — " + title)
        } else {
            if stage.byDistance {
                let km = stage.target / 1000
                let meters = stage.target % 1000
                var parts = [title + "."]
                if km > 0 { parts.append("\(km) " + RunVoiceBank.form(km, ["километр", "километра", "километров"])) }
                if meters > 0 { parts.append("\(meters) " + RunVoiceBank.form(meters, ["метр", "метра", "метров"])) }
                speak(parts.joined(separator: " "))
            } else {
                speak(stage.target > 0 ? title + ". " + duration(Double(stage.target)) : title)
            }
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
            let meters = Int(run.distanceMeters.rounded())
            if units.miles {
                let value = Int((run.distanceMeters / 1609.344 * 100).rounded())
                let whole = value / 100
                let fraction = value % 100
                if fraction == 0 {
                    let unit = RunVoiceBank.form(whole, ["миля", "мили", "миль"])
                    parts.append("Дистанция — \(whole) \(unit).")
                } else {
                    let integer = RunVoiceBank.form(whole, ["целая", "целых", "целых"])
                    let decimal = RunVoiceBank.form(fraction, ["сотая", "сотых", "сотых"])
                    parts.append("Дистанция — \(whole) \(integer) \(fraction) \(decimal) мили.")
                }
            } else {
                let km = meters / 1000
                let m = meters % 1000
                var distance = [String]()
                if km > 0 { distance.append("\(km) " + RunVoiceBank.form(km, ["километр", "километра", "километров"])) }
                if m > 0 || km == 0 { distance.append("\(m) " + RunVoiceBank.form(m, ["метр", "метра", "метров"])) }
                parts.append("Дистанция — " + distance.joined(separator: " "))
            }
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
        let speed = settings.object(forKey: "runVoiceSpeed") as? Double ?? 1
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * Float(min(1.2, max(0.8, speed)))
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .voicePrompt, options: [.duckOthers, .interruptSpokenAudioAndMixWithOthers])
            try AVAudioSession.sharedInstance().setActive(true)
            audioActive = true
        } catch { }
        if preferred.isEmpty, let data = RunVoiceBank.wave(text),
           let next = try? AVAudioPlayer(data: data) {
            next.delegate = self
            next.enableRate = true
            next.rate = Float(min(1.2, max(0.8, speed)))
            queue.append(next)
            playNext()
        } else {
            utterance.voice = Self.resolve(preferred, in: Self.russianVoices())
            synthesizer.speak(utterance)
        }
    }

    private func playNext() {
        guard player == nil else { return }
        while !queue.isEmpty {
            let next = queue.removeFirst()
            if next.play() { player = next; return }
        }
        releaseAudio()
    }

    nonisolated func audioPlayerDidFinishPlaying(_ finished: AVAudioPlayer, successfully flag: Bool) {
        completePlayer(ObjectIdentifier(finished))
    }

    nonisolated func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        completePlayer(ObjectIdentifier(player))
    }

    private nonisolated func completePlayer(_ id: ObjectIdentifier) {
        Task { @MainActor [weak self] in
            guard let self, let active = self.player, ObjectIdentifier(active) == id else { return }
            self.player = nil
            self.playNext()
        }
    }

    func stop() {
        queue.removeAll()
        player?.stop()
        player = nil
        synthesizer.stopSpeaking(at: .immediate)
        releaseAudio()
    }

    private func releaseAudio() {
        guard audioActive, player == nil, !synthesizer.isSpeaking else { return }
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
