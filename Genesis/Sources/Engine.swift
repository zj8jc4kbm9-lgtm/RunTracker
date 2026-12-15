import SwiftUI
import Foundation

struct World {
    let name:String
    let type:String
    let hue:Double
    let gravity:Double
    let cost:Double
    let description:String
}
let worlds:[World] = [
.init(name:"Эреб",type:"Пепельная пустыня",hue:0.07,gravity:1,cost:3000,description:"Мёртвый мир под вечным метеоритным дождём."),
.init(name:"Нивея",type:"Ледяной океан",hue:0.55,gravity:0.92,cost:18000,description:"Под ледяной корой скрываются огромные запасы воды."),
.init(name:"Игнис",type:"Вулканический мир",hue:0.01,gravity:1.15,cost:85000,description:"Потоки лавы и богатые залежи металлов."),
.init(name:"Таласса",type:"Мир штормов",hue:0.60,gravity:1.22,cost:340000,description:"Штормы разрывают плотные облачные слои."),
.init(name:"Вердант",type:"Токсичные джунгли",hue:0.30,gravity:1.30,cost:1200000,description:"Древняя экосистема ждёт восстановления."),
.init(name:"Крион",type:"Кристаллический мир",hue:0.75,gravity:1.42,cost:5000000,description:"Кристаллическая кора преломляет звёздный свет."),
.init(name:"Обсидиан",type:"Тёмная планета",hue:0.83,gravity:1.6,cost:22000000,description:"Нестабильная материя и аномальная гравитация."),
.init(name:"Эдем",type:"Океан света",hue:0.44,gravity:1.85,cost:100000000,description:"Последний мир галактического сектора.")
]
struct Weapon {
    let name:String
    let description:String
    let symbol:String
    let hue:Double
    let damage:Double
    let delay:Double
    let speed:Double
    let cost:Double
}
let weapons:[Weapon] = [
.init(name:"Импульсная пушка",description:"Быстрые точные снаряды",symbol:"scope",hue:0.50,damage:12,delay:0.22,speed:460,cost:0),
.init(name:"Ракетница",description:"Взрыв поражает соседние кометы",symbol:"paperplane.fill",hue:0.07,damage:25,delay:0.65,speed:250,cost:250),
.init(name:"Лазер",description:"Мгновенный луч",symbol:"bolt.horizontal.fill",hue:0.86,damage:9,delay:0.13,speed:800,cost:600),
.init(name:"Дробовик",description:"Пять снарядов веером",symbol:"circle.grid.cross.fill",hue:0.12,damage:10,delay:0.52,speed:350,cost:1000),
.init(name:"Самонаведение",description:"Ракеты преследуют цель",symbol:"location.north.circle.fill",hue:0.31,damage:19,delay:0.35,speed:280,cost:1800),
.init(name:"Тесла",description:"Электричество перескакивает между целями",symbol:"bolt.fill",hue:0.58,damage:22,delay:0.45,speed:800,cost:3000),
.init(name:"Гравитон",description:"Стягивает астероиды к точке попадания",symbol:"circle.dotted",hue:0.77,damage:34,delay:0.85,speed:200,cost:5500),
.init(name:"Криопушка",description:"Замораживает и замедляет кометы",symbol:"snowflake",hue:0.53,damage:16,delay:0.30,speed:400,cost:8500),
.init(name:"Плазма",description:"Раскалённая сфера с большим взрывом",symbol:"flame.fill",hue:0.03,damage:58,delay:0.8,speed:230,cost:14000),
.init(name:"Рельсотрон",description:"Пробивает несколько целей насквозь",symbol:"arrow.up.right",hue:0.67,damage:70,delay:0.9,speed:750,cost:24000),
.init(name:"Антиматерия",description:"Аннигиляция с мощной ударной волной",symbol:"atom",hue:0.91,damage:125,delay:1.1,speed:320,cost:48000),
.init(name:"Сингулярность",description:"Воронка, цепные взрывы и притяжение",symbol:"hurricane",hue:0.72,damage:180,delay:1.4,speed:220,cost:95000)
]
struct Modifier {
    let name:String
    let detail:String
    let icon:String
    let cost:Double
}
let modifiers:[Modifier] = [
.init(name:"Цепная реакция",detail:"Урон переходит на соседние цели",icon:"bolt.fill",cost:6),
.init(name:"Кассетный заряд",detail:"Дополнительные снаряды при выстреле",icon:"circle.grid.3x3.fill",cost:8),
.init(name:"Критическая масса",detail:"Каждое четвёртое попадание наносит тройной урон",icon:"burst.fill",cost:10),
.init(name:"Гравитационная линза",detail:"Притяжение комет к месту удара",icon:"circle.dotted",cost:12),
.init(name:"Заморозка",detail:"Скорость поражённых целей снижается",icon:"snowflake",cost:10),
.init(name:"Фрагментация",detail:"Взрыв создаёт дополнительные ресурсы",icon:"sparkles",cost:14),
.init(name:"Резонанс",detail:"Большая область поражения",icon:"waveform.path",cost:18),
.init(name:"Ускоритель",detail:"Скорострельность +35%",icon:"bolt.circle.fill",cost:20),
.init(name:"Аннигиляция",detail:"Мощный взрыв при уничтожении цели",icon:"atom",cost:30),
.init(name:"Поглотитель",detail:"Ресурсы за уничтожение +60%",icon:"magnet.fill",cost:25)
]
let techBranches = ["Вооружение","Энергетика","Дроны","Геология","Биология","Атмосфера","Артефакты","Гипердвигатель"]
let techIcons = ["scope","bolt.fill","cpu.fill","mountain.2.fill","leaf.fill","cloud.fill","sparkle","globe.americas.fill"]
let techNames:[[String]] = [
["Калибровка","Усиленный ствол","Точное наведение","Плазменный контур","Сверхпроводник","Двойной импульс","Адаптивная баллистика","Резонанс","Квантовый усилитель","Абсолютный удар"],
["Фотоэлементы","Конденсаторы","Термопары","Солнечный парус","Плазменная сеть","Реактор синтеза","Энергоузел","Микрореактор","Вакуумный резонатор","Звёздное ядро"],
["Микродроны","Автопилот","Сканер цели","Рой","Интеллект сбора","Распределённая сеть","Саморепликация","Орбитальные турели","Адаптивный рой","Сверхразум"],
["Спектрометр","Сортировщик","Изотопный анализ","Глубинный бур","Минеральный синтез","Кристаллический резонанс","Литосферный зонд","Ядро планеты","Планетарный разбор","Метаматерия"],
["Микробные культуры","Фотосинтез","Почвенный симбиоз","Споры","Корневая сеть","Лесные массивы","Фауна","Генетическая адаптация","Биосфера","Генезис"],
["Газовые ловушки","Конденсация","Озоновый экран","Водный цикл","Парниковый баланс","Климатический щит","Облачная сеть","Атмосферный купол","Глобальная циркуляция","Зелёный мир"],
["Поиск реликвий","Сканер аномалий","Дешифратор","Реликтовая энергия","Квантовая память","Матрица артефакта","Археология звёзд","Резонанс реликвий","Синтез артефактов","Древнее знание"],
["Орбитальный двигатель","Ионная тяга","Световой парус","Прыжковый контур","Варп-ядро","Кривизна пространства","Мост миров","Гиперпереход","Сеть галактик","Бесконечность"]
]
let relicNames=["Семя первой жизни","Кристалл звёзд","Пульсарное сердце","Лунная печать","Древняя линза","Осколок Эдема","Квантовый янтарь","Сфера пустоты","Реликтовый маяк","ДНК титана","Зеркало времени","Ядро вечности"]
struct GenesisSave:Codable {
    var ore:Double=0
    var energy:Double=0
    var crystals:Int=0
    var world:Int=0
    var sector:Int=0
    var totalOre:Double=0
    var kills:Int=0
    var worldKills:Int=0
    var weapon:Int=0
    var unlocked:Set<Int>=[0]
    var weaponLevels:[Int:Int]=[:]
    var mods:Set<Int>=[]
    var equipped:[Int]=[]
    var alloy:Int = -1
    var research:Set<Int>=[]
    var terraform:[Double]=[0,0,0,0]
    var drones:Int=0
    var collector:Int=0
    var reactor:Int=0
    var scanner:Int=0
    var relics:[Int:Int]=[:]
    var missions:Set<Int>=[]
    var legacy:[Int:Int]=[:]
    var seeds:Int=0
    var last:Date=Date()
    var autoFire:Bool=true
    var expeditionUntil:Date?=nil
    var expeditionRegion:Int=0
}
@MainActor final class Genesis:ObservableObject {
    @Published var s=GenesisSave()
    @Published var notice=""
    @Published var offlineReward:Double=0
    @Published var flash=0
    @Published var wave=1
    private var lastSave=Date()
    private var lastTick=Date()
    private let key="genesis.save.v1"
    init(){
        if let blob=UserDefaults.standard.data(forKey:key),let old=try? JSONDecoder().decode(GenesisSave.self,from:blob){
            s=old
            let dt=max(0,Date().timeIntervalSince(old.last))
            if dt>15 { offline(dt) }
        }
        wave=1+s.worldKills/35
        save()
    }
    var world:World { worlds[s.world] }
    var branchLevels:[Int] { (0..<8).map { b in s.research.filter{$0/10==b}.count } }
    func branch(_ b:Int)->Int { s.research.filter{$0/10==b}.count }
    var terraformProgress:Double { s.terraform.reduce(0,+)/4 }
    var difficulty:Double { pow(2.4,Double(s.world))*pow(2.0,Double(s.sector))*(1+log(1+Double(wave-1))*0.24) }
    var damage:Double {
        let w=weapons[s.weapon]
        let alloyFactor=s.alloy >= 0 ? 1.55:1
        let relicFactor=1+Double(s.relics.values.reduce(0,+))*0.025*(1+Double(branch(6))*0.2)
        return w.damage*pow(1.16,Double(s.weaponLevels[s.weapon,default:0]))*pow(1.14,Double(branch(0)))*(1+Double(s.legacy[0,default:0])*0.2)*alloyFactor*relicFactor
    }
    var fireDelay:Double { max(0.06,weapons[s.weapon].delay / (s.equipped.contains(7) ? 1.35:1) / (1+Double(branch(0))*0.025)) }
    var passiveOre:Double { Double(s.drones)*0.45*pow(1.8,Double(s.world))*pow(1.16,Double(branch(2)))*(1+Double(s.legacy[1,default:0])*0.25) }
    var passiveEnergy:Double { (0.25+Double(s.reactor)*0.6)*pow(1.2,Double(branch(1)))*pow(1.5,Double(s.world)) }
    var rewardMult:Double { pow(1.12,Double(branch(3)))*(1+Double(s.collector)*0.08)*(s.equipped.contains(9) ? 1.6:1)*(1+Double(s.legacy[1,default:0])*0.25) }
    func addOre(_ n:Double){guard n.isFinite && n>0 else{return};s.ore+=n;s.totalOre+=n}
    func destroyed(value:Double,rare:Bool){
        s.kills+=1;s.worldKills+=1;addOre(value*rewardMult);s.energy+=value*0.12
        if rare || Double.random(in:0...1)<0.035+Double(s.scanner)*0.003 {s.crystals+=rare ? 3:1}
        if s.worldKills%35==0 {wave+=1;notice="Волна \(wave) · интенсивность повышена"}
    }
    func tick(){
        let now=Date(),dt=max(0,now.timeIntervalSince(lastTick));lastTick=now
        if dt>15 {offline(dt)}
        else {addOre(passiveOre*dt);s.energy+=passiveEnergy*dt}
        if let end=s.expeditionUntil,now>=end {
            s.expeditionUntil=nil
            let id=Int.random(in:0..<min(relicNames.count,4+s.expeditionRegion*3))
            s.relics[id,default:0]+=1;s.crystals+=4+s.expeditionRegion*4
            notice="Экспедиция: "+relicNames[id]
        }
        if now.timeIntervalSince(lastSave)>5 {save()}
    }
    func offline(_ dt:Double){
        let t=min(dt,28800+Double(s.legacy[2,default:0])*3600)
        let n=passiveOre*t*0.65;addOre(n);s.energy+=passiveEnergy*t*0.65;offlineReward+=n
    }
    func weaponCost(_ id:Int)->Double { ceil(weapons[id].cost*pow(1.8,Double(s.sector))) }
    func buyWeapon(_ id:Int){
        if s.unlocked.contains(id){if s.weapon != id {s.alloy = -1};s.weapon=id;save();return}
        let c=weaponCost(id);guard s.ore>=c else{return}
        s.ore-=c;s.unlocked.insert(id);s.weapon=id;s.alloy = -1;notice="Открыто: "+weapons[id].name;save()
    }
    func upgradeCost(_ id:Int)->Double { ceil((30+weapons[id].cost*0.13)*pow(1.30,Double(s.weaponLevels[id,default:0]))) }
    func upgradeWeapon(_ id:Int){
        let c=upgradeCost(id);guard s.unlocked.contains(id),s.ore>=c else{return}
        s.ore-=c;s.weaponLevels[id,default:0]+=1
    }
    func buyMod(_ i:Int){
        if s.mods.contains(i){
            if s.equipped.contains(i){s.equipped.removeAll{$0==i}}
            else if s.equipped.count<3 {s.equipped.append(i)}
            else {notice="Можно установить до 3 модификаторов"}
            save();return
        }
        let c=Int(modifiers[i].cost);guard s.crystals>=c else{return}
        s.crystals-=c;s.mods.insert(i);if s.equipped.count<3{s.equipped.append(i)};save()
    }
    func fuse(_ i:Int){
        guard i != s.weapon,s.unlocked.contains(i),s.crystals>=12 else{return}
        s.crystals-=12;s.alloy=i;notice=weapons[s.weapon].name+" + "+weapons[i].name;save()
    }
    func techCost(_ id:Int)->Double {ceil(50*pow(2.0,Double(id%10))*(1+Double(id/10)*0.15))}
    func techRequires(_ id:Int)->[Int] {
        let i=id%10,b=id/10
        var arr:[Int]=[]
        if i>0 {arr.append(id-1)}
        if i==4 || i==7 {arr.append(((b+1)%8)*10+i-2)}
        return arr
    }
    func canTech(_ id:Int)->Bool {!s.research.contains(id) && techRequires(id).allSatisfy{s.research.contains($0)} && s.energy>=techCost(id)}
    func buyTech(_ id:Int){guard canTech(id) else{return};s.energy-=techCost(id);s.research.insert(id);notice="Исследовано: "+techNames[id/10][id%10];save()}
    func machineLevel(_ i:Int)->Int {[s.drones,s.collector,s.reactor,s.scanner][i]}
    func machineCost(_ i:Int)->Double {ceil([80.0,120,90,220][i]*pow(1.23,Double(machineLevel(i))))}
    func buyMachine(_ i:Int){
        let c=machineCost(i);guard s.ore>=c else{return}
        s.ore-=c
        switch i{case 0:s.drones+=1;case 1:s.collector+=1;case 2:s.reactor+=1;default:s.scanner+=1}
    }
    func terraformCost(_ i:Int)->Double {
        let p=s.terraform[i]
        return ceil(world.cost*0.018*pow(1.10,p/5)*pow(0.94,Double(branch(i==0 || i==1 ? 5:4))))
    }
    func canTerraform(_ i:Int)->Bool {
        s.terraform[i]<100 && (i==0 || s.terraform[i-1]>=25) && s.ore>=terraformCost(i) && s.energy>=terraformCost(i)*0.16
    }
    func terraform(_ i:Int){
        guard canTerraform(i) else{return}
        let c=terraformCost(i);s.ore-=c;s.energy-=c*0.16;s.terraform[i]=min(100,s.terraform[i]+5)
        if terraformProgress>=100 {notice="Планета восстановлена!";s.seeds+=1}
        save()
    }
    func travel(){
        guard terraformProgress>=100 else{return}
        if s.world==worlds.count-1 {s.world=0;s.sector+=1;s.seeds+=10+branch(7);notice="Открыт новый сектор галактики"}
        else {s.world+=1;s.seeds+=branch(7)/3;notice="Прибытие: "+world.name}
        s.terraform=[0,0,0,0];s.worldKills=0;wave=1;save()
    }
    func launch(_ region:Int){
        let c=pow(3,Double(region))*200
        guard s.expeditionUntil==nil,s.energy>=c,s.world>=region else{return}
        s.energy-=c;s.expeditionRegion=region;s.expeditionUntil=Date().addingTimeInterval(Double(60+region*60));save()
    }
    func missionValue(_ i:Int)->Double {
        switch i%4 {case 0:return Double(s.kills);case 1:return s.totalOre;case 2:return Double(s.research.count);default:return Double(s.world+s.sector*8)}
    }
    func missionTarget(_ i:Int)->Double {
        let tier=i/4+1
        return [Double(tier*100),pow(5,Double(tier))*250,Double(tier*6),Double(tier)][i%4]
    }
    func claim(_ i:Int){guard !s.missions.contains(i),missionValue(i)>=missionTarget(i) else{return};s.missions.insert(i);s.crystals+=2+i/4;s.energy+=Double(50*(i/4+1));save()}
    func legacyCost(_ i:Int)->Int { Int(pow(2.0,Double(s.legacy[i,default:0]))) }
    func upgradeLegacy(_ i:Int){let c=legacyCost(i);guard s.seeds>=c else{return};s.seeds-=c;s.legacy[i,default:0]+=1;save()}
    func save(){s.last=Date();lastSave=s.last;if let b=try? JSONEncoder().encode(s){UserDefaults.standard.set(b,forKey:key)}}
}
func number(_ v:Double)->String {
    if v<1000{return v<10 ? String(format:"%.1f",v):String(format:"%.0f",v)}
    if v>1e15{return String(format:"%.2e",v)}
    let i=min(4,Int(log10(v)/3))
    return String(format:"%.2f",v/pow(1000,Double(i)))+" "+["","тыс","млн","млрд","трлн"][i]
}
