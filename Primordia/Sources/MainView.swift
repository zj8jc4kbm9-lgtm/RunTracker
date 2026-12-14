import SwiftUI
import UIKit

private let ink = Color(red:0.035,green:0.065,blue:0.105)
private let panel = Color(red:0.065,green:0.115,blue:0.16)
private let mint = Color(red:0.48,green:0.98,blue:0.76)
private let gold = Color(red:1,green:0.78,blue:0.42)

struct MainView: View {
    @StateObject private var game = Game()
    @Environment(\.scenePhase) private var phase
    @State private var tab = 0
    @State private var bulk = false
    @State private var showRebirth = false
    @State private var haptics = true
    private let ticker = Timer.publish(every:0.2,on:.main,in:.common).autoconnect()
    var body: some View {
        VStack(spacing:0) {
            header.padding(.horizontal,18).padding(.top,8).padding(.bottom,12)
            ScrollView(showsIndicators:false) {
                VStack(spacing:14) {
                    if tab == 0 { habitat }
                    else if tab == 1 { laboratory }
                    else { archive }
                }.padding(.horizontal,16).padding(.bottom,16)
            }
            navigation
        }
        .background(ink.ignoresSafeArea())
        .foregroundStyle(.white)
        .onReceive(ticker) { _ in if phase == .active { game.tick() } }
        .onChange(of:phase) { _, value in
            if value == .active { game.tick() }
            else { game.save() }
        }
        .alert("Новый цикл",isPresented:$showRebirth) {
            Button("Переродиться",role:.destructive) { game.rebirth();tab=0 }
            Button("Отмена",role:.cancel){}
        } message:{ Text("Энергия, эпоха и улучшения сбросятся. Ты сохранишь открытия и гены и получишь ещё \(game.prestigeReward) генов.") }
    }
    private var header: some View {
        VStack(spacing:12) {
            HStack(alignment:.top) {
                VStack(alignment:.leading,spacing:4) {
                    Text("P R I M O R D I A").font(.system(size:18,weight:.heavy,design:.monospaced)).foregroundStyle(mint)
                    Text("ЛАБОРАТОРИЯ ЭВОЛЮЦИИ").font(.system(size:9,weight:.medium,design:.monospaced)).tracking(1.5).foregroundStyle(.secondary)
                }
                Spacer()
                HStack(spacing:5) {
                    Image(systemName:"sparkle").foregroundStyle(gold)
                    Text("\(game.data.genes)").font(.system(.headline,design:.monospaced))
                }.padding(9).background(panel,in:Capsule())
            }
            HStack {
                VStack(alignment:.leading,spacing:3) {
                    Text("ЭНЕРГИЯ").font(.system(size:10,weight:.bold,design:.monospaced)).foregroundStyle(.secondary)
                    Text(short(game.data.energy)).font(.system(size:33,weight:.semibold,design:.rounded)).monospacedDigit().contentTransition(.numericText()).lineLimit(1).minimumScaleFactor(0.55)
                }
                Spacer()
                VStack(alignment:.trailing,spacing:4) {
                    Text("+\(short(game.passive * game.activeBoost))/с").font(.system(.headline,design:.monospaced)).foregroundStyle(mint)
                    Text("+\(short(game.tapPower * game.activeBoost)) / касание").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }
    private var habitat: some View {
        VStack(spacing:14) {
            HStack {
                VStack(alignment:.leading,spacing:4) {
                    Text("ЭПОХА \(game.data.stage+1) / \(epochs.count)").font(.system(size:10,weight:.bold,design:.monospaced)).foregroundStyle(mint)
                    Text(game.epoch.name).font(.title2.bold())
                    Text(game.epoch.habitat).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if game.activeBoost>1 {
                    Text("×\(Int(game.activeBoost))").font(.title2.bold()).foregroundStyle(gold)
                }
            }
            OrganismView(stage:game.data.stage,hue:game.epoch.hue,levels:game.data.levels,boost:game.activeBoost) {
                game.tap()
                if haptics { UIImpactFeedbackGenerator(style:.soft).impactOccurred(intensity:0.45) }
            }.frame(height:285)
            VStack(alignment:.leading,spacing:10) {
                HStack {
                    Text("Эволюция").font(.headline)
                    Spacer()
                    Text("\(Int(game.progress*100))%").font(.system(.caption,design:.monospaced)).foregroundStyle(mint)
                }
                GeometryReader { geo in
                    ZStack(alignment:.leading) {
                        Capsule().fill(.white.opacity(0.07))
                        Capsule().fill(LinearGradient(colors:[.teal,mint],startPoint:.leading,endPoint:.trailing)).frame(width:geo.size.width*game.progress)
                    }
                }.frame(height:7)
                Text(game.next.map{"Следующая форма: " + $0.name + " · " + short($0.threshold) + " биомассы"} ?? "Ты достиг вершины эволюции. Начни новый цикл или продолжай рост.").font(.caption).foregroundStyle(.secondary)
                if game.canEvolve {
                    Button { game.evolve(); if haptics { UINotificationFeedbackGenerator().notificationOccurred(.success) } } label: {
                        Label("Эволюционировать",systemImage:"sparkles").font(.headline).frame(maxWidth:.infinity).padding(14).foregroundStyle(ink).background(mint,in:RoundedRectangle(cornerRadius:13))
                    }.buttonStyle(.plain)
                }
            }.padding(15).background(panel,in:RoundedRectangle(cornerRadius:18))
            if game.offline>0 {
                Button {game.offline=0} label:{
                    HStack {
                        Image(systemName:"moon.stars.fill").foregroundStyle(mint)
                        VStack(alignment:.leading,spacing:4) {
                            Text("Жизнь продолжалась").font(.headline)
                            Text("+\(short(game.offline)) энергии за время отсутствия").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer();Image(systemName:"checkmark.circle.fill").foregroundStyle(mint)
                    }.padding(15).background(panel,in:RoundedRectangle(cornerRadius:18))
                }.buttonStyle(.plain)
            }
            if let e=game.event {
                Button { game.claimEvent() } label:{
                    HStack {
                        Image(systemName:"sparkles").foregroundStyle(gold).font(.title2)
                        VStack(alignment:.leading,spacing:5) {
                            Text(e.title).font(.headline).foregroundStyle(gold)
                            Text(e.detail).font(.caption)
                        }
                        Spacer();Image(systemName:"chevron.right")
                    }.padding(15).background(gold.opacity(0.1),in:RoundedRectangle(cornerRadius:18))
                }.buttonStyle(.plain)
            }
            if !game.message.isEmpty {
                Text(game.message).font(.caption).foregroundStyle(mint).frame(maxWidth:.infinity,alignment:.leading)
            }
            if game.data.stage>=2 && game.data.choice==nil { branchChoice }
            if let m=mutations.first(where:{game.level($0)==0 && $0.stage<=game.data.stage}) {
                HStack { Text("Следующая мутация").font(.caption).foregroundStyle(.secondary);Spacer();Button("Все мутации"){tab=1}.font(.caption.bold()).foregroundStyle(mint) }
                mutationRow(m)
            }
        }
    }
    private var branchChoice: some View {
        VStack(alignment:.leading,spacing:10) {
            Text("Путь адаптации").font(.headline)
            Text("Выбери специализацию до следующего перерождения.").font(.caption).foregroundStyle(.secondary)
            ForEach(0..<3) { i in
                Button { game.choose(i) } label:{
                    HStack {
                        Image(systemName:["leaf.fill","flame.fill","brain.head.profile"][i]).foregroundStyle([mint,gold,Color.cyan][i]).frame(width:25)
                        VStack(alignment:.leading) {
                            Text(["Автотроф","Хищник","Симбионт"][i]).font(.subheadline.bold())
                            Text(["+25% пассивного дохода","+65% энергии за касание","+12% пассивного дохода"][i]).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer();Image(systemName:"chevron.right").font(.caption)
                    }.padding(10).background(ink,in:RoundedRectangle(cornerRadius:10))
                }.buttonStyle(.plain)
            }
        }.padding(14).background(panel,in:RoundedRectangle(cornerRadius:18))
    }
    private var laboratory: some View {
        VStack(alignment:.leading,spacing:12) {
            HStack {
                VStack(alignment:.leading,spacing:3) {
                    Text("Мутации").font(.title.bold())
                    Text("Развивай свой геном").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button {bulk.toggle()} label:{
                    Text(bulk ? "×10" : "×1").font(.system(.headline,design:.monospaced)).padding(12).background(panel,in:RoundedRectangle(cornerRadius:10)).foregroundStyle(mint)
                }.buttonStyle(.plain)
            }
            if game.data.stage>=2 && game.data.choice==nil { branchChoice }
            ForEach(mutations.filter{$0.stage<=game.data.stage}) { m in mutationRow(m) }
            if let locked = mutations.first(where:{$0.stage>game.data.stage}) {
                HStack {
                    Image(systemName:"lock.fill").foregroundStyle(.secondary)
                    VStack(alignment:.leading) {
                        Text(locked.name).font(.headline)
                        Text("Откроется в эпоху «\(epochs[locked.stage].name)»").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                }.padding(15).background(panel.opacity(0.6),in:RoundedRectangle(cornerRadius:15))
            }
        }
    }
    private func mutationRow(_ m:Mutation)->some View {
        let affordable=game.data.energy>=game.cost(m)
        let tint=[mint,gold,Color.cyan][m.branch]
        return Button {
            game.buy(m,bulk:bulk)
            if haptics { UIImpactFeedbackGenerator(style:.light).impactOccurred() }
        } label:{
            HStack(spacing:12) {
                Image(systemName:m.symbol).font(.system(size:23,weight:.medium)).foregroundStyle(tint).frame(width:46,height:46).background(tint.opacity(0.09),in:RoundedRectangle(cornerRadius:12))
                VStack(alignment:.leading,spacing:4) {
                    Text(m.name).font(.subheadline.bold()).lineLimit(2)
                    Text(m.detail).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                    Text("УР. \(game.level(m))" + (m.output>0 ? "  ·  +\(short(m.output))/с" : "")).font(.system(size:10,weight:.semibold,design:.monospaced)).foregroundStyle(tint)
                }
                Spacer(minLength:4)
                VStack(spacing:4) {
                    Text(short(game.cost(m))).font(.system(.subheadline,design:.monospaced).bold())
                    Text("ЭНЕРГИЯ").font(.system(size:8,weight:.bold))
                }.foregroundStyle(affordable ? ink : Color.white.opacity(0.4)).padding(.horizontal,10).padding(.vertical,9)
                    .background(affordable ? mint : Color.white.opacity(0.06),in:RoundedRectangle(cornerRadius:10))
            }.padding(12).background(panel,in:RoundedRectangle(cornerRadius:15))
        }.buttonStyle(.plain).disabled(!affordable)
    }
    private var archive: some View {
        VStack(alignment:.leading,spacing:14) {
            Text("Генетический архив").font(.title.bold())
            HStack {
                stat("БИОМАССА",short(game.data.biomass))
                stat("ЦИКЛЫ","\(game.data.cycles)")
                stat("ОТКРЫТИЯ","\(game.data.discoveries.count)/8")
            }
            VStack(alignment:.leading,spacing:10) {
                Text("Хроника жизни").font(.headline)
                ForEach(Array(epochs.enumerated()),id:\.offset) { i,e in
                    HStack(spacing:12) {
                        Circle().fill(i<=game.data.stage ? Color(hue:e.hue,saturation:0.7,brightness:0.95) : .gray.opacity(0.2)).frame(width:12,height:12)
                        VStack(alignment:.leading,spacing:3) {
                            Text(i<=game.data.stage ? e.name : "Неизвестная форма").font(.subheadline.bold())
                            if i<=game.data.stage {Text(e.description).font(.caption).foregroundStyle(.secondary)}
                        }
                        Spacer()
                        if i==game.data.stage {Text("СЕЙЧАС").font(.system(size:9,weight:.bold,design:.monospaced)).foregroundStyle(mint)}
                        else {Image(systemName:i<game.data.stage ? "checkmark":"lock").font(.caption).foregroundStyle(.secondary)}
                    }.padding(.vertical,4)
                }
            }.padding(15).background(panel,in:RoundedRectangle(cornerRadius:18))
            VStack(alignment:.leading,spacing:10) {
                Text("Редкие открытия").font(.headline)
                if game.data.discoveries.isEmpty { Text("Поглощай энергию касаниями — иногда это открывает новые гены.").font(.caption).foregroundStyle(.secondary) }
                ForEach(game.data.discoveries,id:\.self) { d in Label(d,systemImage:"sparkle").font(.subheadline).foregroundStyle(gold) }
            }.padding(15).frame(maxWidth:.infinity,alignment:.leading).background(panel,in:RoundedRectangle(cornerRadius:18))
            VStack(alignment:.leading,spacing:9) {
                Text("Перерождение").font(.headline)
                Text("Гены дают постоянный бонус +7,5% к пассивному доходу за каждый ген. Новый цикл доступен с пятой эпохи.").font(.caption).foregroundStyle(.secondary)
                Text("Текущий бонус: ×\(String(format:"%.2f",game.legacy))").font(.subheadline.bold()).foregroundStyle(gold)
                Button {showRebirth=true} label:{
                    Text(game.data.stage>=4 ? "Переродиться · +\(game.prestigeReward) генов" : "Доступно с эпохи 5").font(.subheadline.bold()).frame(maxWidth:.infinity).padding(12).foregroundStyle(game.data.stage>=4 ? ink : .secondary).background(game.data.stage>=4 ? gold : ink,in:RoundedRectangle(cornerRadius:12))
                }.buttonStyle(.plain).disabled(game.data.stage<4)
            }.padding(15).background(panel,in:RoundedRectangle(cornerRadius:18))
            Toggle("Вибрация при взаимодействии",isOn:$haptics).tint(.teal).padding(12).background(panel,in:RoundedRectangle(cornerRadius:15))
            Text("PRIMORDIA · 1.0 · Фантастическая симуляция, не научная модель.").font(.caption2).foregroundStyle(.secondary)
        }
    }
    private func stat(_ label:String,_ value:String)->some View {
        VStack(spacing:6) {
            Text(label).font(.system(size:9,weight:.bold,design:.monospaced)).foregroundStyle(.secondary)
            Text(value).font(.headline).lineLimit(1).minimumScaleFactor(0.5)
        }.frame(maxWidth:.infinity).padding(.vertical,15).background(panel,in:RoundedRectangle(cornerRadius:14))
    }
    private var navigation: some View {
        HStack(spacing:4) {
            ForEach(0..<3) { i in
                Button { tab=i } label:{
                    VStack(spacing:6) {
                        Image(systemName:["circle.hexagongrid.fill","testtube.2","books.vertical.fill"][i]).font(.system(size:21,weight:.medium))
                        Text(["Биом","Мутации","Архив"][i]).font(.system(size:11,weight:.medium))
                    }.foregroundStyle(tab==i ? mint : .gray).frame(maxWidth:.infinity).padding(.vertical,10)
                        .background(tab==i ? mint.opacity(0.08):.clear,in:RoundedRectangle(cornerRadius:13))
                }.buttonStyle(.plain)
            }
        }.padding(.horizontal,16).padding(.top,9).padding(.bottom,5).background(ink)
    }
}
