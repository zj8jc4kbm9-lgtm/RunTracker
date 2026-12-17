import Foundation

// Offline Russian speech clips generated with Silero v5_3_ru, eugene (24 kHz).
enum RunVoiceBank {
    private static let small = "ноль один два три четыре пять шесть семь восемь девять десять одиннадцать двенадцать тринадцать четырнадцать пятнадцать шестнадцать семнадцать восемнадцать девятнадцать".components(separatedBy: " ")
    private static let tens = "0 1 двадцать тридцать сорок пятьдесят шестьдесят семьдесят восемьдесят девяносто".components(separatedBy: " ")
    private static let hundreds = "0 сто двести триста четыреста пятьсот шестьсот семьсот восемьсот девятьсот".components(separatedBy: " ")
    private static let female = Set("миля мили миль минута минуты минут секунда секунды секунд целая целых сотая сотых".components(separatedBy: " "))

    static func form(_ n: Int, _ forms: [String]) -> String {
        if (11...14).contains(n % 100) { return forms[2] }
        switch n % 10 {
        case 1: return forms[0]
        case 2...4: return forms[1]
        default: return forms[2]
        }
    }

    private static func number(_ n: Int, feminine: Bool) -> [String] {
        if n == 0 { return [small[0]] }
        var result = [String]()
        if n >= 1000 {
            result += number(n / 1000, feminine: true)
            result.append(form(n / 1000, ["тысяча", "тысячи", "тысяч"]))
        }
        let h = n / 100 % 10
        if h > 0 { result.append(hundreds[h]) }
        if n % 100 >= 20 { result.append(tens[n / 10 % 10]) }
        let end = n % 100 >= 20 ? n % 10 : n % 100
        if end > 0 {
            result.append(feminine && end == 1 ? "одна" : feminine && end == 2 ? "две" : small[end])
        }
        return result
    }

    static func words(_ text: String, keys: Set<String>) -> [String]? {
        let tokens = text.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
        var expanded = [String]()
        for (i, token) in tokens.enumerated() {
            if let n = Int(token), (0..<1_000_000).contains(n) {
                expanded += number(n, feminine: i + 1 < tokens.count && female.contains(tokens[i+1]))
            } else {
                expanded.append(token)
            }
        }
        var result = [String]()
        var i = 0
        while i < expanded.count {
            var j = min(i + 8, expanded.count)
            while j > i && !keys.contains(expanded[i..<j].joined(separator: " ")) { j -= 1 }
            guard j > i else { return nil }
            result.append(expanded[i..<j].joined(separator: " "))
            i = j
        }
        return result
    }

    // Little-endian header length, JSON index, then mono signed 16-bit PCM.
    @MainActor private static let bank: (data: Data, ranges: [String: Range<Int>])? = {
        guard let url = Bundle.main.url(forResource: "Eugene", withExtension: "bin"),
              let data = try? Data(contentsOf: url, options: .mappedIfSafe), data.count >= 4 else { return nil }
        let start = 4 + data.prefix(4).reversed().reduce(0) { $0 * 256 + Int($1) }
        guard start <= data.count,
              let index = try? JSONDecoder().decode([String: [Int]].self, from: data.subdata(in: 4..<start))
        else { return nil }
        var ranges = [String: Range<Int>]()
        for (key, entry) in index {
            guard entry.count == 2, entry[0] >= 0, entry[0] <= data.count - start,
                  entry[1] > 0, entry[1] <= data.count - start - entry[0] else { return nil }
            let offset = start + entry[0]
            ranges[key] = offset..<(offset + entry[1])
        }
        return (data, ranges)
    }()

    @MainActor static func wave(_ text: String) -> Data? {
        guard let bank, let list = words(text, keys: Set(bank.ranges.keys)), !list.isEmpty else { return nil }
        var pcm = Data()
        for word in list {
            guard let range = bank.ranges[word] else { return nil }
            pcm.append(bank.data[range])
        }
        var data = Data("RIFF".utf8)
        func append(_ value: Int, _ count: Int = 4) {
            for i in 0..<count { data.append(UInt8(truncatingIfNeeded: value >> (8 * i))) }
        }
        append(36 + pcm.count)
        data.append(Data("WAVEfmt ".utf8))
        append(16)
        append(1, 2)
        append(1, 2)
        append(24000)
        append(48000)
        append(2, 2)
        append(16, 2)
        data.append(Data("data".utf8))
        append(pcm.count)
        data.append(pcm)
        return data
    }
}
