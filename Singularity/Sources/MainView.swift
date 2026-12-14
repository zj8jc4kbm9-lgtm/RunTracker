import SwiftUI
import UIKit

private let bg=Color(red:0.025,green:0.035,blue:0.075)
private let card=Color(red:0.065,green:0.09,blue:0.16)
private let cyan=Color(red:0.40,green:0.84,blue:1)
private let gold=Color(red:1,green:0.77,blue:0.39)
private let hues:[Color]=[.cyan,.yellow,.mint,.purple,.orange,.pink,.indigo,.teal]
struct MainView:View {
    @StateObject private var game=Cosmos()
    @Environment(\.scenePhase) private var phase
    @State private var tab=0
    @State private var category=0
    @State private var branch=0
    @State private var quantity=1
    @State private var reset=0
    @State private var haptics=true
    private let ticker=Timer.publish(every:0.3,on:.main,in:.common).autoconnect()
    var body:some View {
        VStack(spacing:0) {
            header.padding(.horizontal,16).padding(.top,6).padding(.bottom,10)
            ScrollView(showsIndicators:false) {
                VStack(spacing:14) {
                    switch tab {
                    case 0: cosmos
                    case 1: industry
                    case 2: research
                    case 3: exploration
                    default: legacy
                    }
                }.padding(.horizontal,14).padding(.bottom,16)
            }
            nav
        }
        .background(bg.ignoresSafeArea()).foregroundStyle(.white)
        .onReceive(ticker){_ in if phase == .active {game.tick()}}
        .onChange(of:phase){_,p in if p == .active {game.tick()} else {game.save()}}
        .alert(reset==2 ? "Новая вселенная" : "Гравитационный коллапс",isPresented:Binding(get:{reset != 0},set:{if !$0 {reset=0}})) {
            Button("Подтвердить",role:.destructive){if reset==2 {game.newUniverse()} else {game.collapse()};reset=0;tab=0}
            Button("Отмена",role:.cancel){reset=0}
        } message:{Text("Ресурсы, сооружения и исследования текущего цикла будут сброшены. Открытия и артефакты сохранятся.")}
    }
    private var header:some View {
        VStack(spacing:10) {
            HStack {
                VStack(alignment:.leading,spacing:4) {
                    Text("S I N G U L A R I T Y").font(.system(size:16,weight:.heavy,design:.monospaced)).foregroundStyle(cyan)
                    Text("КОСМИЧЕСКАЯ ЛАБОРАТОРИЯ").font(.system(size:9,weight:.medium,design:.monospaced)).tracking(1).foregroundStyle(.secondary)
                }
                Spacer()
                VStack(alignment:.trailing,spacing:3) {
                    Text("ЭПОХА \(game.s.stage+1)/12").font(.system(size:10,weight:.bold,design:.monospaced)).foregroundStyle(gold)
                    Text("ЦИКЛ \(game.s.prestige+1)").font(.caption2).foregroundStyle(.secondary)
                }
            }
            HStack(spacing:6) {
                ForEach(0..<3) {r in
                    VStack(alignment:.leading,spacing:4) {
                        Label(resourceNames[r].uppercased(),systemImage:resourceIcons[r]).font(.system(size:9,weight:.semibold,design:.monospaced)).foregroundStyle(hues[r]).lineLimit(1).minimumScaleFactor(0.65)
                        Text(fmt(game.s.r[r])).font(.system(size:20,weight:.semibold,design:.rounded)).lineLimit(1).minimumScaleFactor(0.5).monospacedDigit()
                        Text("+\(fmt(game.rate(r)))/с").font(.system(size:10,design:.monospaced)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.5)
                    }.padding(9).frame(maxWidth:.infinity,alignment:.leading).background(card,in:RoundedRectangle(cornerRadius:12))
                }
            }
            if game.s.stage>=5 {
                HStack {
                    Label("Антиматерия \(fmt(game.s.r[3]))",systemImage:"atom").foregroundStyle(.purple)
                    Spacer()
                    if game.s.stage>=7 {Label("Хрониты \(fmt(game.s.r[4]))",systemImage:"hourglass").foregroundStyle(.orange)}
                }.font(.caption2)
            }
        }
    }
    private var cosmos:some View {
        VStack(spacing:14) {
            HStack {
                VStack(alignment:.leading,spacing:4) {
                    Text("ОБЪЕКТ \(String(format:"%02d",game.s.stage+1))").font(.system(size:10,weight:.bold,design:.monospaced)).foregroundStyle(cyan)
                    Text(stageNames[game.s.stage]).font(.title2.bold())
                }
                Spacer()
                Image(systemName:"view.3d").font(.title2).foregroundStyle(cyan)
            }
            PlanetView(stage:game.s.stage){game.tap();if haptics {UIImpactFeedbackGenerator(style:.soft).impactOccurred(intensity:0.4)}}
                .frame(height:280).clipShape(RoundedRectangle(cornerRadius:22))
                .overlay(alignment:.topLeading){Text("3D  /  LIVE").font(.system(size:10,weight:.bold,design:.monospaced)).foregroundStyle(cyan).padding(10).allowsHitTesting(false)}
            Text("Вращай пальцем · Своди пальцы для масштаба").font(.caption2).foregroundStyle(.secondary)
            Button {game.tap();if haptics {UIImpactFeedbackGenerator(style:.soft).impactOccurred()}} label:{
                HStack {Image(systemName:"scope");Text("Захватить материю");Spacer();Text("+\(fmt(game.tapPower))").monospacedDigit()}
                    .font(.subheadline.bold()).padding(14).foregroundStyle(bg).background(cyan,in:RoundedRectangle(cornerRadius:13))
            }.buttonStyle(.plain)
            VStack(alignment:.leading,spacing:10) {
                Text(stageDescriptions[game.s.stage]).font(.caption).foregroundStyle(.secondary)
                HStack {Text("Следующая эпоха").font(.headline);Spacer();Text("\(Int(game.progress*100))%").foregroundStyle(cyan).font(.caption.monospacedDigit())}
                ProgressView(value:game.progress).tint(cyan)
                if let target=game.nextStage {
                    Text("\(stageNames[game.s.stage+1]) · \(fmt(target)) общей материи").font(.caption).foregroundStyle(.secondary)
                    if game.s.stage>=2 {Text("Исследования: \(game.nodeCount)/\(game.s.stage*3)").font(.caption).foregroundStyle(game.stageGate ? .green : gold)}
                    action("Эволюционировать",enabled:game.canEvolve){game.evolve()}
                } else {Text("Метавселенная достигнута").foregroundStyle(gold)}
            }.padding(14).background(card,in:RoundedRectangle(cornerRadius:18))
            if game.offlineReward>0 {
                Button {game.offlineReward=0} label:{Label("Офлайн: +\(fmt(game.offlineReward)) материи",systemImage:"moon.stars.fill").font(.subheadline.bold()).padding(13).frame(maxWidth:.infinity).background(card,in:RoundedRectangle(cornerRadius:13))}.buttonStyle(.plain)
            }
            if let e=game.event {
                Button {game.claimEvent()} label:{
                    HStack {Image(systemName:"sparkles").foregroundStyle(gold);VStack(alignment:.leading){Text(e.title).font(.headline);Text(e.description).font(.caption).foregroundStyle(.secondary)};Spacer();Image(systemName:"chevron.right")}
                    .padding(14).background(gold.opacity(0.12),in:RoundedRectangle(cornerRadius:15))
                }.buttonStyle(.plain)
            }
            if !game.notice.isEmpty {Text(game.notice).font(.caption).foregroundStyle(cyan).frame(maxWidth:.infinity,alignment:.leading)}
            HStack {Text("Быстрый доступ").font(.headline);Spacer();Button("Производство"){tab=1}.font(.caption.bold()).foregroundStyle(cyan)}
            buildingRow(0,0)
        }
    }
    private var industry:some View {
        VStack(alignment:.leading,spacing:12) {
            HStack {Text("Инфраструктура").font(.title2.bold());Spacer()
                Button {quantity=quantity==1 ? 10 : quantity==10 ? 100 : 1} label:{Text("×\(quantity)").font(.headline.monospacedDigit()).padding(10).background(card,in:RoundedRectangle(cornerRadius:10))}.buttonStyle(.plain)
            }
            Text("Каждые 25 уровней сооружения усиливают его производство. Новые типы требуют развития предыдущего.").font(.caption).foregroundStyle(.secondary)
            ScrollView(.horizontal,showsIndicators:false) {
                HStack {ForEach(0..<5){r in
                    Button {category=r} label:{Label(resourceNames[r],systemImage:resourceIcons[r]).font(.caption.bold()).padding(10).background(category==r ? hues[r].opacity(0.2):card,in:Capsule()).foregroundStyle(category==r ? hues[r]:.secondary)}.buttonStyle(.plain)
                }}
            }
            if game.s.stage<unlockStages[category] {Text("Откроется в эпоху «\(stageNames[unlockStages[category]])»").font(.subheadline).foregroundStyle(gold)}
            ForEach(0..<8){g in buildingRow(category,g)}
            if game.branchLevel(5)>=10 {Toggle("Автопокупка сооружений",isOn:$game.s.auto).tint(cyan).padding(14).background(card,in:RoundedRectangle(cornerRadius:15))}
        }
    }
    private func buildingRow(_ r:Int,_ g:Int)->some View {
        let open=game.unlocked(r,g),cost=game.buildingCost(r,g),currency=game.buildingCurrency(r)
        let available=open && game.s.r[currency]>=cost
        return Button {
            game.buy(r,g,quantity)
            if haptics {UIImpactFeedbackGenerator(style:.light).impactOccurred()}
        } label:{
            HStack(spacing:10) {
                Image(systemName:open ? resourceIcons[r]:"lock.fill").font(.title3).foregroundStyle(open ? hues[r]:.gray).frame(width:40,height:44).background(bg,in:RoundedRectangle(cornerRadius:10))
                VStack(alignment:.leading,spacing:4) {
                    Text(generatorNames[r][g]).font(.subheadline.bold()).lineLimit(2)
                    if open {
                        Text("Ур. \(game.level(r,g)) · +\(fmt(game.unitOutput(r,g)))/с").font(.caption2).foregroundStyle(.secondary)
                    } else {Text("Эпоха \(unlockStages[r]+g+1)"+(g>0 ? " · пред. ур. 5":"")).font(.caption2).foregroundStyle(.secondary)}
                }
                Spacer(minLength:2)
                if open {
                    VStack(alignment:.trailing,spacing:3) {Text(fmt(cost)).font(.subheadline.bold().monospacedDigit());Text(resourceNames[currency]).font(.system(size:9))}
                        .padding(8).foregroundStyle(available ? bg:.secondary).background(available ? hues[r]:bg,in:RoundedRectangle(cornerRadius:9))
                }
            }.padding(11).background(card.opacity(open ? 1:0.55),in:RoundedRectangle(cornerRadius:14))
        }.buttonStyle(.plain).disabled(!available)
    }
    private var research:some View {
        VStack(alignment:.leading,spacing:12) {
            HStack {Text("Дерево технологий").font(.title2.bold());Spacer();Text("\(game.nodeCount)/128").font(.headline.monospacedDigit()).foregroundStyle(cyan)}
            Text("Восемь направлений. Узлы связаны prerequisites: продвигай смежные ветви, чтобы открыть глубокие исследования.").font(.caption).foregroundStyle(.secondary)
            LazyVGrid(columns:[GridItem(.flexible()),GridItem(.flexible())],spacing:8) {
                ForEach(0..<8){b in
                    Button {branch=b} label:{
                        HStack(spacing:7) {Image(systemName:branchIcons[b]).foregroundStyle(hues[b]);Text(branchNames[b]).font(.caption.bold()).lineLimit(1).minimumScaleFactor(0.7);Spacer(minLength:0);Text("\(game.branchLevel(b))/16").font(.system(size:10,design:.monospaced)).foregroundStyle(.secondary)}
                            .padding(10).background(branch==b ? hues[b].opacity(0.16):card,in:RoundedRectangle(cornerRadius:12))
                            .overlay(RoundedRectangle(cornerRadius:12).stroke(branch==b ? hues[b].opacity(0.6):.clear,lineWidth:1))
                    }.buttonStyle(.plain)
                }
            }
            ForEach(0..<16){i in
                let n=ResearchNode(branch:branch,index:i)
                VStack(spacing:3) {
                    if i>0 {Rectangle().fill(game.s.research.contains(n.id-1) ? hues[branch]:Color.gray.opacity(0.3)).frame(width:2,height:9)}
                    researchRow(n)
                }
            }
        }
    }
    private func researchRow(_ n:ResearchNode)->some View {
        let done=game.s.research.contains(n.id),available=game.canResearch(n)
        let missing=n.requires.filter{!game.s.research.contains($0)}
        return Button {game.study(n)} label:{
            HStack(alignment:.top,spacing:10) {
                ZStack {
                    Circle().fill(done ? hues[n.branch].opacity(0.22):bg).frame(width:38,height:38)
                    Image(systemName:done ? "checkmark":missing.isEmpty ? branchIcons[n.branch]:"lock.fill").foregroundStyle(done || missing.isEmpty ? hues[n.branch]:.gray)
                }
                VStack(alignment:.leading,spacing:5) {
                    Text(n.name).font(.subheadline.bold())
                    Text(n.effect).font(.caption).foregroundStyle(.secondary)
                    if !done {
                        Text("Данные \(fmt(n.cost)) + \(resourceNames[n.secondary].lowercased()) \(fmt(n.secondaryCost))").font(.caption2).foregroundStyle(available ? cyan:.secondary)
                        if game.s.stage<n.requiredStage {Text("Требуется эпоха \(n.requiredStage+1)").font(.caption2).foregroundStyle(gold)}
                        if !missing.isEmpty {Text("Связи: "+missing.map{technologies[$0/16][$0%16]}.joined(separator:", ")).font(.caption2).foregroundStyle(gold)}
                    }
                }
                Spacer(minLength:2)
                if available {Image(systemName:"plus.circle.fill").foregroundStyle(cyan)}
            }.padding(12).background(card,in:RoundedRectangle(cornerRadius:14))
                .overlay(RoundedRectangle(cornerRadius:14).stroke(available ? cyan.opacity(0.6):.clear,lineWidth:1))
        }.buttonStyle(.plain).disabled(!available)
    }
    private var exploration:some View {
        VStack(alignment:.leading,spacing:13) {
            Text("Экспедиции").font(.title2.bold())
            Text("Отправляй зонды за редкими объектами и артефактами. Экспедиции продолжаются в офлайне.").font(.caption).foregroundStyle(.secondary)
            if let end=game.expeditionEnd {
                HStack {Image(systemName:"location.north.circle.fill").foregroundStyle(cyan);Text("Зонд в пути");Spacer();Text("\(max(0,Int(end.timeIntervalSinceNow))) с").monospacedDigit()}
                    .padding(14).background(card,in:RoundedRectangle(cornerRadius:14))
            }
            ForEach(0..<4){region in
                VStack(alignment:.leading,spacing:7) {
                    Text(["Пояс астероидов","Дальний космос","Горизонт событий","Межгалактическая пустота"][region]).font(.headline)
                    Text("Эпоха \(region*2+3) · \(45+region*45) с · \(fmt(pow(10,Double(region+2)))) энергии").font(.caption).foregroundStyle(.secondary)
                    action("Запустить зонд",enabled:game.expeditionEnd==nil && game.s.stage>=region*2+2 && game.s.r[1]>=pow(10,Double(region+2))){game.launch(region)}
                }.padding(13).background(card,in:RoundedRectangle(cornerRadius:15))
            }
            Text("Артефакты").font(.title3.bold())
            Text("Можно активировать один артефакт. Повторные находки повышают его уровень.").font(.caption).foregroundStyle(.secondary)
            ForEach(0..<artifactNames.count){i in
                Button {game.s.selectedArtifact=game.s.selectedArtifact==i ? -1:i;game.save()} label:{
                    HStack {Image(systemName:"seal.fill").foregroundStyle(gold);VStack(alignment:.leading){Text(artifactNames[i]).font(.subheadline.bold());Text("Уровень \(game.s.artifacts[i,default:0])").font(.caption).foregroundStyle(.secondary)};Spacer();Image(systemName:game.s.selectedArtifact==i ? "checkmark.circle.fill":"circle").foregroundStyle(cyan)}
                        .padding(12).background(card,in:RoundedRectangle(cornerRadius:13))
                }.buttonStyle(.plain).disabled(game.s.artifacts[i,default:0]==0)
            }
            Text("Каталог · \(game.s.discoveries.count)/24").font(.title3.bold())
            ForEach(0..<discoveries.count){i in
                HStack {Image(systemName:game.s.discoveries.contains(i) ? "sparkle":"lock.fill").foregroundStyle(game.s.discoveries.contains(i) ? gold:.gray);Text(game.s.discoveries.contains(i) ? discoveries[i]:"Неизвестный объект").font(.subheadline);Spacer()}.padding(10)
            }
        }
    }
    private var legacy:some View {
        VStack(alignment:.leading,spacing:14) {
            Text("Наследие").font(.title2.bold())
            HStack {
                stat("ТЁМНАЯ МАТЕРИЯ",fmt(game.s.darkMatter))
                stat("ЭНТРОПИЯ",fmt(game.s.entropy))
                stat("ВСЕЛЕННЫЕ","\(game.s.universes)")
            }
            VStack(alignment:.leading,spacing:8) {
                Text("I · Коллапс").font(.headline)
                Text("С эпохи звезды можно сбросить текущую систему и получить тёмную материю для постоянных улучшений.").font(.caption).foregroundStyle(.secondary)
                action("Коллапс · +\(fmt(game.collapseReward))",enabled:game.collapseReward>0){reset=1}
                Text("II · Космогенез").font(.headline)
                Text("С галактики и 100 тёмной материи можно начать новую вселенную. Энтропия сохраняется.").font(.caption).foregroundStyle(.secondary)
                action("Новая вселенная · +\(fmt(game.universeReward))",enabled:game.universeReward>0){reset=2}
            }.padding(14).background(card,in:RoundedRectangle(cornerRadius:17))
            Text("Постоянные улучшения").font(.title3.bold())
            ForEach(0..<6){i in
                let names=["Тёмное ядро","+30% продукции","Гравитационный импульс","Вневременная память","Первичное вещество","Древнее знание"]
                let details=["+30% общей продукции","−7% стоимости сооружений","+35% силы захвата","+1 час офлайна и +4% эффективности","+1000 стартовой материи","+100 стартовых данных"]
                Button {game.buyPermanent(i)} label:{
                    HStack {VStack(alignment:.leading,spacing:4){Text(names[i]).font(.subheadline.bold());Text(details[i]).font(.caption2).foregroundStyle(.secondary);Text("Ур. \(game.s.permanent[i,default:0])").font(.caption2).foregroundStyle(gold)};Spacer();Text(fmt(game.permanentCost(i))).font(.headline.monospacedDigit()).foregroundStyle(gold)}
                        .padding(12).background(card,in:RoundedRectangle(cornerRadius:13))
                }.buttonStyle(.plain).disabled(game.s.darkMatter<game.permanentCost(i))
            }
            Text("Стратегия производства").font(.title3.bold())
            Text("Одна специализация даёт +50% выбранному ресурсу. Меняй её в зависимости от текущих целей.").font(.caption).foregroundStyle(.secondary)
            ForEach(0..<6){i in
                Button {game.s.policy=i;game.save()} label:{
                    HStack {Text(i==0 ? "Сбалансированная":resourceNames[i-1]);Spacer();Image(systemName:game.s.policy==i ? "checkmark.circle.fill":"circle").foregroundStyle(cyan)}.padding(10).background(card,in:RoundedRectangle(cornerRadius:10))
                }.buttonStyle(.plain)
            }
            Text("Контракты · \(game.s.missions.count)/36").font(.title3.bold())
            ForEach(missions){m in
                let done=game.s.missions.contains(m.id),ready=game.missionValue(m)>=m.target
                Button {game.claim(m)} label:{
                    VStack(alignment:.leading,spacing:6) {
                        HStack {Text(m.title).font(.subheadline.bold());Spacer();Text(done ? "Получено":"+ \(fmt(m.reward)) данных").font(.caption2).foregroundStyle(done ? .green:cyan)}
                        Text(m.detail+" · "+fmt(m.target)).font(.caption2).foregroundStyle(.secondary)
                        ProgressView(value:min(1,game.missionValue(m)/m.target)).tint(done ? .green:cyan)
                    }.padding(12).background(card,in:RoundedRectangle(cornerRadius:13))
                }.buttonStyle(.plain).disabled(done || !ready)
            }
            Toggle("Вибрация",isOn:$haptics).tint(cyan)
            Text("SINGULARITY 1.0 · Фантастическая космология").font(.caption2).foregroundStyle(.secondary)
        }
    }
    private func stat(_ label:String,_ value:String)->some View {
        VStack(spacing:6){Text(label).font(.system(size:8,weight:.bold,design:.monospaced)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.6);Text(value).font(.headline).foregroundStyle(gold).lineLimit(1).minimumScaleFactor(0.6)}.frame(maxWidth:.infinity).padding(.vertical,12).background(card,in:RoundedRectangle(cornerRadius:12))
    }
    private func action(_ text:String,enabled:Bool,perform:@escaping ()->Void)->some View {
        Button(action:perform){Text(text).font(.subheadline.bold()).frame(maxWidth:.infinity).padding(12).foregroundStyle(enabled ? bg:.secondary).background(enabled ? cyan:bg,in:RoundedRectangle(cornerRadius:11))}.buttonStyle(.plain).disabled(!enabled)
    }
    private var nav:some View {
        HStack(spacing:2) {
            ForEach(0..<5){i in
                Button {tab=i} label:{
                    VStack(spacing:5){Image(systemName:["globe.americas.fill","building.2.fill","point.3.connected.trianglepath.dotted","location.north.circle.fill","infinity"][i]).font(.system(size:20,weight:.medium));Text(["Космос","Добыча","Наука","Зонды","Циклы"][i]).font(.system(size:10,weight:.medium))}
                        .foregroundStyle(tab==i ? cyan:.gray).frame(maxWidth:.infinity).padding(.vertical,10).background(tab==i ? cyan.opacity(0.08):.clear,in:RoundedRectangle(cornerRadius:12))
                }.buttonStyle(.plain)
            }
        }.padding(.horizontal,10).padding(.top,8).padding(.bottom,4).background(bg)
    }
}
