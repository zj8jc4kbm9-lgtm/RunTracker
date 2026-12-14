import SwiftUI
import Foundation

struct Mutation: Identifiable {
    let id: String
    let name: String
    let detail: String
    let symbol: String
    let base: Double
    let output: Double
    let stage: Int
    let branch: Int
}

struct Epoch {
    let name: String
    let habitat: String
    let threshold: Double
    let hue: Double
    let description: String
}

let epochs: [Epoch] = [
    .init(name:"Протоклетка", habitat:"Первичный океан", threshold:0, hue:0.46, description:"Первая мембрана отделяет жизнь от хаоса."),
    .init(name:"Прокариот", habitat:"Гидротермальные источники", threshold:180, hue:0.39, description:"Метаболизм научился превращать минералы в энергию."),
    .init(name:"Эукариот", habitat:"Световые глубины", threshold:2200, hue:0.52, description:"Симбиоз дал клетке собственные энергетические станции."),
    .init(name:"Колония", habitat:"Микробный риф", threshold:18000, hue:0.60, description:"Клетки объединяются и делят функции."),
    .init(name:"Многоклеточный", habitat:"Кембрийский океан", threshold:160000, hue:0.74, description:"Ткани, органы и первые нервные сети."),
    .init(name:"Хищник", habitat:"Бездонный шельф", threshold:1400000, hue:0.88, description:"Сложное тело и охота меняют пищевую цепь."),
    .init(name:"Симбионт", habitat:"Биолюминесцентный лес", threshold:12000000, hue:0.33, description:"Тысячи организмов действуют как единое целое."),
    .init(name:"Коллективный разум", habitat:"Планетарная сеть", threshold:100000000, hue:0.56, description:"Разум выходит за пределы отдельного тела."),
    .init(name:"Сверхорганизм", habitat:"Живая планета", threshold:800000000, hue:0.12, description:"Целая биосфера становится одним организмом.")
]
let mutations: [Mutation] = [
    .init(id:"membrane",name:"Мембрана",detail:"Пассивное поглощение",symbol:"circle.hexagongrid.fill",base:12,output:0.8,stage:0,branch:0),
    .init(id:"enzyme",name:"Ферменты",detail:"Ускорение обмена",symbol:"bolt.fill",base:35,output:2,stage:0,branch:0),
    .init(id:"cilia",name:"Реснички",detail:"Больше энергии за касание",symbol:"wind",base:24,output:0,stage:0,branch:1),
    .init(id:"photo",name:"Фотосинтез",detail:"Энергия света",symbol:"sun.max.fill",base:100,output:6,stage:1,branch:0),
    .init(id:"repair",name:"Репарация ДНК",detail:"Повышает шанс редких мутаций",symbol:"cross.case.fill",base:160,output:3,stage:1,branch:2),
    .init(id:"mito",name:"Митохондрии",detail:"Энергетические станции",symbol:"capsule.fill",base:500,output:28,stage:2,branch:0),
    .init(id:"predation",name:"Фагоцитоз",detail:"Усиленное ручное питание",symbol:"mouth.fill",base:650,output:12,stage:2,branch:1),
    .init(id:"quorum",name:"Сигнальные молекулы",detail:"Клеточная кооперация",symbol:"point.3.connected.trianglepath.dotted",base:3800,output:150,stage:3,branch:2),
    .init(id:"matrix",name:"Матрикс",detail:"Рост биомассы колонии",symbol:"square.grid.3x3.fill",base:6000,output:240,stage:3,branch:0),
    .init(id:"neuron",name:"Нейроны",detail:"Координация тканей",symbol:"brain.head.profile",base:32000,output:1300,stage:4,branch:2),
    .init(id:"muscle",name:"Мышечные волокна",detail:"Активное питание",symbol:"waveform.path",base:42000,output:1700,stage:4,branch:1),
    .init(id:"venom",name:"Биотоксины",detail:"Охота на конкурентов",symbol:"drop.triangle.fill",base:280000,output:10500,stage:5,branch:1),
    .init(id:"symbio",name:"Эндосимбиоз",detail:"Объединение метаболизма",symbol:"link.circle.fill",base:2200000,output:90000,stage:6,branch:0),
    .init(id:"mycelium",name:"Мицелий",detail:"Распределённая сеть",symbol:"point.3.filled.connected.trianglepath.dotted",base:3500000,output:140000,stage:6,branch:2),
    .init(id:"hive",name:"Коллективное сознание",detail:"Разум всей колонии",symbol:"sparkles",base:18000000,output:850000,stage:7,branch:2),
    .init(id:"biosphere",name:"Биосфера",detail:"Планетарный метаболизм",symbol:"globe.americas.fill",base:140000000,output:7000000,stage:8,branch:0)
]
struct SaveData: Codable {
    var energy: Double = 0
    var biomass: Double = 0
    var stage: Int = 0
    var genes: Int = 0
    var cycles: Int = 0
    var levels: [String:Int] = [:]
    var discoveries: [String] = []
    var taps: Int = 0
    var last: Date = Date()
    var choice: Int? = nil
    var eventCount: Int = 0
}
struct BioEvent {
    let title: String
    let detail: String
    let multiplier: Double
    let genes: Int
}

@MainActor final class Game: ObservableObject {
    @Published var data = SaveData()
    @Published var message = ""
    @Published var offline: Double = 0
    @Published var event: BioEvent?
    @Published var boostUntil = Date.distantPast
    @Published var boost = 1.0
    private var lastTick = Date()
    private var lastSave = Date()
    private var nextEvent = Date().addingTimeInterval(35)
    private let key = "primordia.save.v1"
    init() {
        if let blob = UserDefaults.standard.data(forKey:key), let saved = try? JSONDecoder().decode(SaveData.self,from:blob) {
            data = saved
            let seconds = min(43200,max(0,Date().timeIntervalSince(saved.last)))
            let reward = seconds * passive * 0.65
            if seconds > 30 && reward > 1 { gain(reward); offline = reward }
        }
        save()
    }
    var epoch: Epoch { epochs[data.stage] }
    var legacy: Double { 1 + Double(data.genes) * 0.075 }
    var branchMultiplier: Double { data.choice == 0 ? 1.25 : data.choice == 2 ? 1.12 : 1 }
    var passive: Double {
        let sum = mutations.reduce(0.35) { $0 + $1.output * Double(level($1)) }
        let diversity = 1 + Double(data.levels.values.filter{$0 > 0}.count) * 0.035
        return sum * legacy * branchMultiplier * diversity
    }
    var tapPower: Double {
        let active = Double(data.levels["cilia",default:0]) * 1.5 + Double(data.levels["predation",default:0]) * 12 + Double(data.levels["muscle",default:0]) * 80
        return (1 + active + passive * 0.55) * (data.choice == 1 ? 1.65 : 1)
    }
    var activeBoost: Double { Date() < boostUntil ? boost : 1 }
    var next: Epoch? { data.stage + 1 < epochs.count ? epochs[data.stage+1] : nil }
    var progress: Double {
        guard let next else { return 1 }
        return min(1,max(0,(data.biomass - epoch.threshold)/(next.threshold-epoch.threshold)))
    }
    var canEvolve: Bool { next.map { data.biomass >= $0.threshold } ?? false }
    func level(_ m:Mutation)->Int { data.levels[m.id,default:0] }
    func cost(_ m:Mutation)->Double { ceil(m.base * pow(1.17,Double(level(m)))) }
    func gain(_ value:Double) { guard value.isFinite && value > 0 else{return}; data.energy += value; data.biomass += value }
    func tap() {
        data.taps += 1
        gain(tapPower*activeBoost)
        let chance = min(0.13,0.008 + Double(data.levels["repair",default:0])*0.002)
        if Double.random(in:0...1) < chance {
            let names = ["Светящаяся мембрана","Кристаллическое ядро","Адаптивные белки","Резонансный ген","Симбиотический импульс","Древний геном","Фрактальная ткань","Квантовый рецептор"]
            let available = names.filter{!data.discoveries.contains($0)}
            if let found = available.randomElement() { data.discoveries.append(found); data.genes += 1; message = "Редкая находка: " + found }
            else { gain(passive*15) }
        }
    }
    func buy(_ m:Mutation, bulk:Bool) {
        guard m.stage <= data.stage else{return}
        var bought = 0
        for _ in 0..<(bulk ? 10 : 1) {
            let c = cost(m); guard data.energy >= c else{break}
            data.energy -= c; data.levels[m.id,default:0] += 1; bought += 1
        }
        if bought > 0 { message = m.name + " +" + String(bought); save() }
    }
    func evolve() {
        guard canEvolve else{return}
        data.stage += 1; data.genes += 1; message = "Новая эпоха: " + epoch.name; save()
    }
    func choose(_ branch:Int) { guard data.stage >= 2 && data.choice == nil else{return}; data.choice = branch; save() }
    func tick() {
        let now = Date(), dt = max(0,now.timeIntervalSince(lastTick)); lastTick = now
        if dt > 30 { let reward = min(dt,43200)*passive*0.65; gain(reward); offline += reward }
        else { gain(min(dt,2)*passive*activeBoost) }
        if now >= nextEvent && event == nil {
            nextEvent = now.addingTimeInterval(Double.random(in:45...80))
            event = [
                BioEvent(title:"Питательный поток",detail:"Уловить поток: ×3 доход на 25 секунд",multiplier:3,genes:0),
                BioEvent(title:"Древний геном",detail:"Поглотить фрагмент: +2 гена",multiplier:1,genes:2),
                BioEvent(title:"Солнечная вспышка",detail:"Адаптироваться: ×5 доход на 15 секунд",multiplier:5,genes:0)
            ].randomElement()
        }
        if now.timeIntervalSince(lastSave)>5 { save() }
    }
    func claimEvent() {
        guard let e = event else{return}
        data.eventCount += 1; data.genes += e.genes
        if e.multiplier > 1 { boost = e.multiplier; boostUntil = Date().addingTimeInterval(e.multiplier == 5 ? 15 : 25) }
        message = e.title; event = nil; save()
    }
    var prestigeReward:Int { max(0,Int(log10(max(1,data.biomass)))-3)*3 + data.stage }
    func rebirth() {
        guard data.stage >= 4 else{return}
        let old = data
        data = SaveData(genes:old.genes+prestigeReward, cycles:old.cycles+1, discoveries:old.discoveries)
        boostUntil = .distantPast; event = nil; message = "Новый цикл жизни"; save()
    }
    func save() {
        data.last = Date(); lastSave = data.last
        if let blob = try? JSONEncoder().encode(data) { UserDefaults.standard.set(blob,forKey:key) }
    }
    func resetClock() { lastTick = Date() }
}
func short(_ n:Double)->String {
    if n < 1000 { return n < 10 ? String(format:"%.1f",n) : String(format:"%.0f",n) }
    let units = ["тыс.","млн","млрд","трлн"]
    var value = n; var i = -1
    while value >= 1000 && i < units.count-1 { value /= 1000; i += 1 }
    return String(format:"%.2f",value) + " " + units[max(0,i)]
}
