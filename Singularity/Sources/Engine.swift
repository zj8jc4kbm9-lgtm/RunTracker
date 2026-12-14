import SwiftUI
import Foundation

let resourceNames = ["Материя","Энергия","Данные","Антиматерия","Хрониты","Сингулярность"]
let resourceIcons = ["circle.hexagongrid.fill","bolt.fill","waveform.path","atom","hourglass","sparkle"]
let branchNames = ["Добыча","Энергетика","Наука","Гравитация","Инженерия","Автоматика","Антиматерия","Хронодинамика"]
let branchIcons = ["cube.fill","bolt.circle.fill","brain","circle.dotted","gearshape.2.fill","cpu.fill","atom","hourglass"]
let stageNames = ["Космическая пыль","Планетезималь","Протопланета","Каменистая планета","Газовый гигант","Протозвезда","Звезда","Нейтронная звезда","Чёрная дыра","Звёздная система","Галактика","Метавселенная"]
let stageThresholds: [Double] = [0,500,7000,100000,1500000,25000000,450000000,8e9,1.5e11,3e12,6e13,1.2e15]
let stageDescriptions = ["В холодном вакууме зарождается первая структура.","Частицы соединяются под действием гравитации.","Аккреция формирует плотное ядро.","Геологические процессы создают поверхность.","Газовая оболочка удерживает огромные массы.","Ядро разогревается до термоядерных температур.","Термоядерный синтез преобразует массу.","Коллапс сжимает остаток звезды.","Горизонт событий захватывает вещество.","Орбитальные структуры образуют систему.","Миллиарды звёзд связаны гравитацией.","Новые законы пространства рождают вселенные."]
let technologies: [[String]] = [
["Пылевые ловушки","Магнитные сети","Сортировка изотопов","Орбитальные буровые","Роботы-шахтёры","Распад астероидов","Глубинная экстракция","Гравитационные карьеры","Молекулярный разбор","Квантовый синтез","Разбор планет","Материальный конденсатор","Звёздный экстрактор","Вакуумная конденсация","Фабрика вещества","Галактический рудник"],
["Солнечные паруса","Термопары","Ионные батареи","Реактор деления","Плазменное кольцо","Термоядерный синтез","Солнечные зеркала","Аннигиляционный реактор","Рой Дайсона","Энергия вращения","Аккреционная турбина","Вакуумный резонатор","Квантовые флуктуации","Экстрактор Хокинга","Звёздный генератор","Бесконечное ядро"],
["Спектрометр","Радиотелескоп","Лабораторный модуль","Нейросеть анализа","Квантовый сенсор","Орбитальная обсерватория","Симуляция материи","Субатомный микроскоп","Предсказание коллапса","Квантовый компьютер","Генератор гипотез","Пространственная топология","Теория горизонта","Космическая память","Метафизическая лаборатория","Абсолютное знание"],
["Аккреционный диск","Орбитальная механика","Приливный захват","Гравитационная линза","Сжатие ядра","Орбитальный резонанс","Контроль массы","Искривление пространства","Гравитационный лазер","Стабилизация коллапса","Микросингулярность","Метрика Керра","Мост Эйнштейна","Локальная кривизна","Гравитационный разлом","Горизонт вселенной"],
["Наносборщик","Композитный корпус","Модульные станции","Конвейер атомов","Орбитальная верфь","Саморепликация","Мегаструктура","Распределённая фабрика","Звёздный лифт","Сфера Дайсона","Планетарная инженерия","Космический транспорт","Гиперпространственный узел","Молекулярный архитектор","Галактический конструктор","Фабрика миров"],
["Автосбор","Диспетчер ресурсов","Протокол приоритетов","Самодиагностика","Параллельные потоки","Адаптивные алгоритмы","Автономные зонды","Нейронное управление","Распределённый разум","Самооптимизация","Автопокупка","Автоисследование","Автопроизводство","Автокосмогенез","Сверхразум","Полная автономия"],
["Ловушка позитронов","Магнитная изоляция","Синтез антиатомов","Антипротонный луч","Стабильная антиматерия","Антиядро","Аннигиляционный ускоритель","Негативная масса","Квантовый вакуум","Антизвезда","Парадокс материи","Тёмный сектор","Антигалактика","Инверсия симметрии","Энергия пустоты","Абсолютная инверсия"],
["Атомные часы","Релятивистская поправка","Временной датчик","Замедление времени","Хронополе","Временной буфер","Петля времени","Сдвиг причинности","Хронорезонанс","Временной двигатель","Склад времени","Параллельные истории","Перезапись причин","Хронологический узел","Вневременная структура","Вечность"]
]
let generatorNames = [
["Сборщик пыли","Дрон","Карьер","Астероидный комплекс","Планетарный рудник","Звёздный экстрактор","Галактическая фабрика","Метафабрика"],
["Фотопанель","Турбина","Реактор","Термоядерный блок","Рой Дайсона","Аккреционная станция","Вакуумный генератор","Энергия вселенной"],
["Сенсор","Лаборатория","Обсерватория","Квантовый процессор","Симулятор звёзд","Нейронная сеть","Библиотека галактик","Абсолютный вычислитель"],
["Ловушка","Ускоритель","Антиатомный завод","Аннигиляционный комплекс","Антизвёздный реактор","Вакуумный инвертор","Тёмная фабрика","Антивселенная"],
["Хронометр","Хронокамера","Темпоральный реактор","Петля","Временная фабрика","Причинный узел","Синтез вечности","Хроновселенная"]
]
let unlockStages = [0,1,2,5,7]
struct ResearchNode: Identifiable {
    let branch:Int
    let index:Int
    var id:Int { branch*16+index }
    var name:String { technologies[branch][index] }
    var requiredStage:Int { max(branch == 6 ? 5 : branch == 7 ? 7 : 0,index/2) }
    var cost:Double { 8 * pow(2.15,Double(index)) * (1+Double(branch)*0.13) }
    var secondary:Int { branch == 6 ? 3 : branch == 7 ? 4 : branch == 1 ? 1 : 0 }
    var secondaryCost:Double { 15 * pow(3.0,Double(index)) }
    var requires:[Int] {
        var ids:[Int] = []
        if index>0 { ids.append(id-1) }
        if index>=4 && index%4==0 { ids.append(((branch+1)%8)*16+index-3) }
        if index>=8 && index%4==0 { ids.append(((branch+3)%8)*16+index-5) }
        return ids
    }
    var effect:String {
        switch branch {
        case 0:return "+12% добычи материи"
        case 1:return "+12% выработки энергии"
        case 2:return "+14% производства данных"
        case 3:return "+10% всей продукции; усиление притяжения"
        case 4:return "−4% стоимости сооружений"
        case 5:return "+6% всей продукции; автоматизация"
        case 6:return "+18% производства антиматерии"
        default:return "+18% хронитов и офлайн-дохода"
        }
    }
}
struct Mission:Identifiable {
    let id:Int
    let title:String
    let detail:String
    let target:Double
    let reward:Double
}
let missions:[Mission] = (0..<36).map { i in
    let k=i%4, tier=i/4
    let target = [pow(10,Double(tier+2)),Double((tier+1)*20),Double((tier+1)*8),Double(tier+1)][k]
    let title = ["Накопление массы","Инфраструктура","Научный прорыв","Космическая эпоха"][k]
    return Mission(id:i,title:title+" "+String(tier+1),detail:["Собрать материи","Построить сооружений","Исследовать технологий","Достичь эпохи"][k],target:target,reward:pow(2.2,Double(tier))*10)
}
struct CosmosSave:Codable {
    var r:[Double] = [0,0,0,0,0,0]
    var lifetime:Double = 0
    var stage:Int = 0
    var buildings:[Int:Int] = [:]
    var research:Set<Int> = []
    var permanent:[Int:Int] = [:]
    var missions:Set<Int> = []
    var prestige:Int = 0
    var universes:Int = 0
    var entropy:Double = 0
    var darkMatter:Double = 0
    var probes:Int = 0
    var discoveries:Set<Int> = []
    var taps:Int = 0
    var last:Date = Date()
    var auto:Bool = false
    var expeditionFinish:Date? = nil
    var expeditionZone:Int = 0
    var policy:Int = 0
    var artifacts:[Int:Int] = [:]
    var selectedArtifact:Int = -1
    var totalSeconds:Double = 0
}
struct CosmicEvent {
    let title:String
    let description:String
    let resource:Int
    let multiplier:Double
}
let discoveries = ["Ледяной обломок","Радиосигнал","Тёмная комета","Пульсар","Древний зонд","Гравитационная аномалия","Кристалл вакуума","Пустая галактика","Фрагмент горизонта","Квантовая реликвия","Хроноосколок","Семя вселенной","Антизвёздный след","Сфера неизвестного происхождения","Пространственный узел","Осколок причинности","Нейтринный шторм","Сверхплотный объект","Космический шрам","Первичная сингулярность","Зеркальная звезда","Фантомная орбита","Реликтовое эхо","Последний наблюдатель"]
let artifactNames = ["Печать массы","Ядро света","Кристалл знания","Линза гравитации","Ключ времени","Сердце пустоты"]
@MainActor final class Cosmos:ObservableObject {
    @Published var s=CosmosSave()
    @Published var notice=""
    @Published var offlineReward:Double=0
    @Published var event:CosmicEvent?
    @Published var boostUntil=Date.distantPast
    @Published var boostResource = -1
    @Published var boostMultiplier=1.0
    var expeditionEnd:Date? { s.expeditionFinish }
    var expeditionRegion:Int { s.expeditionZone }
    private var lastTick=Date()
    private var lastSave=Date()
    private var nextEvent=Date().addingTimeInterval(60)
    private var lastAuto=Date()
    private let key="singularity.save.v1"
    init() {
        if let blob=UserDefaults.standard.data(forKey:key),let saved=try? JSONDecoder().decode(CosmosSave.self,from:blob) {
            s=saved
            let dt=max(0,Date().timeIntervalSince(saved.last))
            if dt>15 { offline(dt) }
        }
        save()
    }
    var nodeCount:Int { s.research.count }
    var nextStage:Double? { s.stage<stageThresholds.count-1 ? stageThresholds[s.stage+1] : nil }
    var progress:Double {
        guard let nextStage else{return 1}
        return max(0,min(1,(s.lifetime-stageThresholds[s.stage])/(nextStage-stageThresholds[s.stage])))
    }
    var canEvolve:Bool { guard let n=nextStage else{return false};return s.lifetime>=n && stageGate }
    var stageGate:Bool { s.stage<2 || nodeCount>=s.stage*3 }
    func branchLevel(_ b:Int)->Int { s.research.filter{$0/16==b}.count }
    func level(_ r:Int,_ g:Int)->Int { s.buildings[r*8+g,default:0] }
    var global:Double {
        let artifact = s.selectedArtifact==3 ? 1+Double(s.artifacts[3,default:0])*0.15 : 1
        return pow(1.10,Double(branchLevel(3))) * pow(1.06,Double(branchLevel(5))) * (1+Double(s.permanent[0,default:0])*0.30) * (1+Double(s.universes)*0.7) * artifact
    }
    func unlocked(_ r:Int,_ g:Int)->Bool { r<5 && s.stage>=unlockStages[r]+g && (g==0 || level(r,g-1)>=5) }
    func buildingCost(_ r:Int,_ g:Int)->Double {
        let start=([15.0,30,120,1000,5000][r])*pow(14,Double(g))
        return ceil(start*pow(1.18,Double(level(r,g)))*pow(0.96,Double(branchLevel(4)))*pow(0.93,Double(s.permanent[1,default:0])))
    }
    func buildingCurrency(_ r:Int)->Int { r==0 ? 0 : r-1 }
    func unitOutput(_ r:Int,_ g:Int)->Double { [0.7,0.28,0.06,0.008,0.0015][r]*pow(11,Double(g)) }
    func rate(_ r:Int)->Double {
        guard r<5 && s.stage>=unlockStages[r] else{return 0}
        var total = r==0 ? 0.1 : 0
        for g in 0..<8 { let n=level(r,g);total += unitOutput(r,g)*Double(n)*pow(1.5,Double(n/25)) }
        let branch=[0,1,2,6,7][r]
        let mult=[1.12,1.12,1.14,1.18,1.18][r]
        let policy = s.policy==r+1 ? 1.5 : 1
        let artifact = s.selectedArtifact==r ? 1+Double(s.artifacts[r,default:0])*0.2 : 1
        let eventFactor=boostResource==r && Date()<boostUntil ? boostMultiplier : 1
        let resonance = 1+log10(1+s.r[(r+1)%5])*0.06
        return total*pow(mult,Double(branchLevel(branch)))*global*policy*artifact*eventFactor*resonance
    }
    var tapPower:Double { (1+rate(0)*0.08)*pow(1.13,Double(branchLevel(3)))*(1+Double(s.permanent[2,default:0])*0.35) }
    func gain(_ r:Int,_ value:Double) {
        guard value.isFinite && value>0 else{return}
        s.r[r]=min(1e150,s.r[r]+value)
        if r==0 { s.lifetime=min(1e150,s.lifetime+value) }
    }
    func tap() { s.taps+=1;gain(0,tapPower) }
    func buy(_ r:Int,_ g:Int,_ count:Int) {
        guard unlocked(r,g) else{return}
        let currency=buildingCurrency(r)
        for _ in 0..<min(count,100) {
            let cost=buildingCost(r,g)
            guard s.r[currency]>=cost else{break}
            s.r[currency]-=cost;s.buildings[r*8+g,default:0]+=1
        }
    }
    func canResearch(_ n:ResearchNode)->Bool {
        s.stage>=n.requiredStage && !s.research.contains(n.id) && n.requires.allSatisfy{s.research.contains($0)} && s.r[2]>=n.cost+(n.secondary==2 ? n.secondaryCost : 0) && s.r[n.secondary]>=n.secondaryCost
    }
    func study(_ n:ResearchNode) {
        guard canResearch(n) else{return}
        s.r[2]-=n.cost;s.r[n.secondary]-=n.secondaryCost;s.research.insert(n.id)
        notice="Открыто: "+n.name;save()
    }
    func evolve() {
        guard canEvolve else{return}
        s.stage+=1;notice="Новая эпоха: "+stageNames[s.stage];save()
    }
    func offline(_ dt:Double) {
        let cap=21600+Double(s.permanent[3,default:0])*3600
        let seconds=min(dt,cap)
        let efficiency=min(1.0,0.40+Double(branchLevel(7))*0.025+Double(s.permanent[3,default:0])*0.04)
        let rates=(0..<5).map{rate($0)}
        for r in 0..<5 { gain(r,rates[r]*seconds*efficiency) }
        offlineReward+=rates[0]*seconds*efficiency
    }
    func tick() {
        let now=Date(),dt=max(0,now.timeIntervalSince(lastTick));lastTick=now
        if dt>15 { offline(dt) }
        else {
            let rates=(0..<5).map{rate($0)}
            for r in 0..<5 { gain(r,rates[r]*dt) }
            s.totalSeconds+=dt
        }
        if now>=nextEvent && event==nil {
            let r=Int.random(in:0...min(4,s.stage>=7 ? 4 : s.stage>=5 ? 3 : s.stage>=2 ? 2 : s.stage))
            event=CosmicEvent(title:["Метеорный поток","Солнечный шторм","Реликтовый сигнал","Вакуумный разрыв","Временная аномалия"][r],description:"Усиление "+resourceNames[r].lowercased()+" ×4 на 30 секунд",resource:r,multiplier:4)
            nextEvent=now.addingTimeInterval(Double.random(in:90...150))
        }
        if let end=expeditionEnd,now>=end {
            s.expeditionFinish=nil
            let available=(0..<discoveries.count).filter{!s.discoveries.contains($0) && $0<=expeditionRegion*6+5}
            if let found=available.randomElement() { s.discoveries.insert(found);notice="Экспедиция: "+discoveries[found] }
            else { gain(2,max(5,rate(2)*90)) }
            let a=Int.random(in:0..<artifactNames.count)
            if Double.random(in:0...1)<0.4 {s.artifacts[a,default:0]+=1;notice+=" · Артефакт: "+artifactNames[a]}
            s.probes+=1
        }
        if s.auto && branchLevel(5)>=10 && now.timeIntervalSince(lastAuto)>3 {
            lastAuto=now
            for r in 0..<5 { for g in (0..<8).reversed() where unlocked(r,g) { if s.r[buildingCurrency(r)]>buildingCost(r,g)*3 {buy(r,g,1);break} } }
        }
        if now.timeIntervalSince(lastSave)>5 {save()}
    }
    func claimEvent() {
        guard let e=event else{return}
        boostResource=e.resource;boostMultiplier=e.multiplier;boostUntil=Date().addingTimeInterval(30)
        event=nil;notice=e.title
    }
    func launch(_ region:Int) {
        guard expeditionEnd==nil && s.stage>=region*2+2 else{return}
        let cost=pow(10,Double(region+2))
        guard s.r[1]>=cost else{return}
        s.r[1]-=cost;s.expeditionZone=region
        s.expeditionFinish=Date().addingTimeInterval(Double(45+region*45))
        notice="Зонд отправлен"
    }
    func missionValue(_ m:Mission)->Double {
        switch m.id%4 {
        case 0:return s.lifetime
        case 1:return Double(s.buildings.values.reduce(0,+))
        case 2:return Double(nodeCount)
        default:return Double(s.stage)
        }
    }
    func claim(_ m:Mission) { guard !s.missions.contains(m.id) && missionValue(m)>=m.target else{return};s.missions.insert(m.id);gain(2,m.reward);notice="Задание выполнено" }
    var collapseReward:Double { s.stage>=6 ? floor(pow(max(1,s.lifetime/1e8),0.28)) : 0 }
    var universeReward:Double { s.stage>=10 && s.darkMatter+collapseReward>=100 ? floor(sqrt((s.darkMatter+collapseReward)/100)) : 0 }
    func collapse() {
        guard collapseReward>0 else{return}
        let old=s, reward=collapseReward
        s=CosmosSave()
        s.prestige=old.prestige+1;s.darkMatter=old.darkMatter+reward;s.permanent=old.permanent
        s.universes=old.universes;s.entropy=old.entropy;s.discoveries=old.discoveries;s.artifacts=old.artifacts;s.selectedArtifact=old.selectedArtifact
        gain(0,1000*Double(s.permanent[4,default:0]));gain(2,100*Double(s.permanent[5,default:0]))
        event=nil;s.expeditionFinish=nil;boostUntil = .distantPast;notice="Коллапс завершён";save()
    }
    func permanentCost(_ id:Int)->Double { ceil([1,2,2,3,5,8][id]*pow(1.8,Double(s.permanent[id,default:0]))) }
    func buyPermanent(_ id:Int) {
        let c=permanentCost(id);guard s.darkMatter>=c else{return}
        s.darkMatter-=c;s.permanent[id,default:0]+=1
        if id==4 {gain(0,1000)}
        if id==5 {gain(2,100)}
        save()
    }
    func newUniverse() {
        guard universeReward>0 else{return}
        let reward=universeReward,old=s
        s=CosmosSave();s.universes=old.universes+1;s.entropy=old.entropy+reward;s.discoveries=old.discoveries;s.artifacts=old.artifacts
        s.permanent[0]=Int(s.entropy);event=nil;s.expeditionFinish=nil;boostUntil = .distantPast;notice="Рождена новая вселенная";save()
    }
    func save() { s.last=Date();lastSave=s.last;if let blob=try? JSONEncoder().encode(s){UserDefaults.standard.set(blob,forKey:key)} }
}
func fmt(_ v:Double)->String {
    if !v.isFinite {return "∞"}
    if v<1000 {return v<10 ? String(format:"%.2f",v):String(format:"%.0f",v)}
    if v>=1e15 {return String(format:"%.2e",v)}
    let i=min(4,Int(log10(v)/3))
    return String(format:"%.2f",v/pow(1000,Double(i)))+" "+["","тыс","млн","млрд","трлн"][i]
}
