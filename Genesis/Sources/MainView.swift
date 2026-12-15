import SwiftUI
import SpriteKit
import UIKit

private let night=Color(red:0.025,green:0.035,blue:0.075)
private let panel=Color(red:0.065,green:0.09,blue:0.15)
private let mint=Color(red:0.42,green:0.97,blue:0.76)
private let amber=Color(red:1,green:0.75,blue:0.4)
private let lavender=Color(red:0.75,green:0.62,blue:1)
private let blue=Color(red:0.42,green:0.78,blue:1)
private let colors:[Color]=[mint,amber,lavender,blue,.green,.cyan,.pink,.indigo]

struct MainView:View {
    @StateObject private var game=Genesis()
    @State private var battle:Battle?
    @Environment(\.scenePhase) private var phase
    @State private var tab=0
    @State private var armory=0
    @State private var techBranch=0
    @State private var showTravel=false
    private let ticker=Timer.publish(every:0.35,on:.main,in:.common).autoconnect()
    var body:some View {
        VStack(spacing:0){
            header.padding(.horizontal,15).padding(.top,5).padding(.bottom,9)
            if tab==0{combat}
            else {
                ScrollView(showsIndicators:false){
                    VStack(spacing:13){
                        switch tab{case 1:arsenal;case 2:planet;case 3:research;default:archive}
                    }.padding(.horizontal,14).padding(.bottom,16)
                }
            }
            nav
        }
        .background(night.ignoresSafeArea()).foregroundStyle(.white)
        .onAppear{if battle==nil{battle=Battle(game:game)}}
        .onReceive(ticker){_ in if phase == .active{game.tick()}}
        .onChange(of:phase){_,p in if p == .active{game.tick()}else{game.save()}}
        .alert("Покинуть планету?",isPresented:$showTravel){Button("В путь"){game.travel();tab=0};Button("Отмена",role:.cancel){}} message:{Text("Оружие, исследования и ресурсы сохранятся. Следующая планета потребует более мощного оборудования.")}
    }
    private var header:some View {
        VStack(spacing:9){
            HStack{
                VStack(alignment:.leading,spacing:4){
                    Text("G E N E S I S").font(.system(size:18,weight:.heavy,design:.monospaced)).foregroundStyle(mint)
                    Text("REBIRTH OF WORLDS").font(.system(size:9,weight:.semibold,design:.monospaced)).tracking(1.7).foregroundStyle(.secondary)
                }
                Spacer()
                VStack(alignment:.trailing,spacing:3){
                    Text("СЕКТОР \(game.s.sector+1) · \(game.s.world+1)/8").font(.system(size:10,weight:.bold,design:.monospaced)).foregroundStyle(amber)
                    Text(game.world.name.uppercased()).font(.caption.bold())
                }
            }
            HStack(spacing:7){
                resource("МЕТАЛЛ",number(game.s.ore),"hexagon.fill",mint)
                resource("ЭНЕРГИЯ",number(game.s.energy),"bolt.fill",amber)
                resource("КРИСТАЛЛЫ","\(game.s.crystals)","diamond.fill",lavender)
            }
        }
    }
    private func resource(_ label:String,_ value:String,_ icon:String,_ tint:Color)->some View {
        VStack(alignment:.leading,spacing:5){
            Label(label,systemImage:icon).font(.system(size:9,weight:.bold,design:.monospaced)).foregroundStyle(tint).lineLimit(1).minimumScaleFactor(0.65)
            Text(value).font(.system(size:20,weight:.semibold,design:.rounded)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.45)
        }.padding(9).frame(maxWidth:.infinity,alignment:.leading).background(panel,in:RoundedRectangle(cornerRadius:12))
    }
    private var combat:some View {
        VStack(spacing:8){
            HStack {
                VStack(alignment:.leading,spacing:3){
                    Text(game.world.type).font(.subheadline.bold())
                    Text("ВОЛНА \(game.wave)  ·  СБИТО \(game.s.worldKills)").font(.system(size:10,weight:.medium,design:.monospaced)).foregroundStyle(.secondary)
                }
                Spacer()
                Button{game.s.autoFire.toggle();game.save()}label:{
                    Label(game.s.autoFire ? "АВТО":"РУЧНОЙ",systemImage:game.s.autoFire ? "scope":"hand.tap").font(.system(size:10,weight:.bold,design:.monospaced)).padding(9)
                        .foregroundStyle(game.s.autoFire ? mint:.secondary).background(panel,in:Capsule())
                }.buttonStyle(.plain)
            }.padding(.horizontal,15)
            GeometryReader{geo in
                if let scene=battle {
                    SpriteView(scene:scene,options:[.ignoresSiblingOrder]).frame(width:geo.size.width,height:geo.size.height)
                }
            }.clipShape(RoundedRectangle(cornerRadius:18)).padding(.horizontal,9)
            if game.offlineReward>0{
                Button{game.offlineReward=0}label:{Text("Офлайн-добыча: +\(number(game.offlineReward)) · забрать").font(.caption.bold()).foregroundStyle(mint)}.buttonStyle(.plain)
            }
            HStack(spacing:10){
                Image(systemName:weapons[game.s.weapon].symbol).font(.title2).foregroundStyle(mint).frame(width:36)
                VStack(alignment:.leading,spacing:4){
                    Text(weapons[game.s.weapon].name).font(.subheadline.bold()).lineLimit(1)
                    Text("Урон \(number(game.damage)) · \(String(format:"%.1f",1/game.fireDelay))/с").font(.caption2).foregroundStyle(.secondary)
                    if game.s.alloy>=0{Text("+ "+weapons[game.s.alloy].name).font(.caption2).foregroundStyle(lavender)}
                }
                Spacer()
                Button{game.upgradeWeapon(game.s.weapon)}label:{
                    VStack(spacing:4){Text("УЛУЧШИТЬ").font(.system(size:9,weight:.heavy,design:.monospaced));Text(number(game.upgradeCost(game.s.weapon))).font(.subheadline.bold().monospacedDigit())}
                        .padding(9).foregroundStyle(night).background(mint,in:RoundedRectangle(cornerRadius:10))
                }.buttonStyle(.plain).disabled(game.s.ore<game.upgradeCost(game.s.weapon)).opacity(game.s.ore<game.upgradeCost(game.s.weapon) ? 0.4:1)
            }.padding(10).background(panel,in:RoundedRectangle(cornerRadius:14)).padding(.horizontal,14)
            HStack{
                Text("Терраформирование").font(.caption.bold());Spacer()
                Text("\(Int(game.terraformProgress))%").font(.caption.monospacedDigit()).foregroundStyle(mint)
            }.padding(.horizontal,16)
            ProgressView(value:game.terraformProgress/100).tint(mint).padding(.horizontal,16).padding(.bottom,5)
        }
    }
    private var arsenal:some View {
        VStack(alignment:.leading,spacing:12){
            Text("Арсенал").font(.title.bold())
            HStack(spacing:6){
                ForEach(0..<3){i in
                    Button{armory=i}label:{Text(["Оружие","Сплавы","Модули"][i]).font(.subheadline.bold()).frame(maxWidth:.infinity).padding(.vertical,11).background(armory==i ? mint.opacity(0.16):panel,in:RoundedRectangle(cornerRadius:12)).foregroundStyle(armory==i ? mint:.secondary)}.buttonStyle(.plain)
                }
            }
            if armory==0{
                Text("Выбирай оружие под стиль боя. Улучшения сохраняются отдельно для каждого типа.").font(.caption).foregroundStyle(.secondary)
                ForEach(0..<weapons.count){i in weaponRow(i)}
            }else if armory==1{
                VStack(alignment:.leading,spacing:7){
                    Text("Лаборатория сплавов").font(.headline)
                    Text("Основное оружие: "+weapons[game.s.weapon].name).foregroundStyle(mint).font(.subheadline.bold())
                    Text("Добавь свойства второго оружия и получи +55% урона. Стоимость синтеза: 12 кристаллов.").font(.caption).foregroundStyle(.secondary)
                    if game.s.alloy>=0{
                        Text("Активный сплав: "+weapons[game.s.alloy].name).font(.subheadline.bold()).foregroundStyle(lavender)
                        action("Разделить сплав",true){game.s.alloy = -1;game.save()}
                    }
                }.padding(14).background(panel,in:RoundedRectangle(cornerRadius:15))
                ForEach(game.s.unlocked.sorted().filter{$0 != game.s.weapon},id:\.self){i in
                    HStack{
                        Image(systemName:weapons[i].symbol).font(.title2).foregroundStyle(lavender)
                        VStack(alignment:.leading,spacing:4){Text(weapons[i].name).font(.subheadline.bold());Text(weapons[i].description).font(.caption2).foregroundStyle(.secondary)}
                        Spacer()
                        Button{game.fuse(i)}label:{Text("12 ◈").font(.caption.bold()).padding(10).background(lavender.opacity(0.14),in:RoundedRectangle(cornerRadius:9)).foregroundStyle(lavender)}.buttonStyle(.plain).disabled(game.s.crystals<12)
                    }.padding(12).background(panel,in:RoundedRectangle(cornerRadius:14))
                }
            }else{
                Text("Установлено \(game.s.equipped.count)/3. Сочетай модули для изменения физики атак.").font(.caption).foregroundStyle(.secondary)
                ForEach(0..<modifiers.count){i in
                    let m=modifiers[i],owned=game.s.mods.contains(i),active=game.s.equipped.contains(i)
                    Button{game.buyMod(i)}label:{
                        HStack(spacing:11){
                            Image(systemName:m.icon).font(.title3).foregroundStyle(lavender).frame(width:35)
                            VStack(alignment:.leading,spacing:4){Text(m.name).font(.subheadline.bold());Text(m.detail).font(.caption).foregroundStyle(.secondary)}
                            Spacer(minLength:4)
                            Text(active ? "АКТИВЕН":owned ? "ВКЛ.":"\(Int(m.cost)) ◈").font(.system(size:10,weight:.bold,design:.monospaced)).foregroundStyle(active ? mint:lavender)
                        }.padding(12).background(panel,in:RoundedRectangle(cornerRadius:14))
                    }.buttonStyle(.plain).disabled(!owned && game.s.crystals<Int(m.cost))
                }
            }
        }
    }
    private func weaponRow(_ i:Int)->some View {
        let w=weapons[i],owned=game.s.unlocked.contains(i),selected=game.s.weapon==i
        return VStack(spacing:9){
            Button{game.buyWeapon(i)}label:{
                HStack(spacing:11){
                    Image(systemName:w.symbol).font(.system(size:25)).foregroundStyle(Color(hue:w.hue,saturation:0.6,brightness:1)).frame(width:46,height:46).background(night,in:RoundedRectangle(cornerRadius:11))
                    VStack(alignment:.leading,spacing:4){
                        Text(w.name).font(.subheadline.bold())
                        Text(w.description).font(.caption2).foregroundStyle(.secondary)
                        Text("База \(Int(w.damage)) · \(String(format:"%.1f",1/w.delay))/с").font(.caption2).foregroundStyle(mint)
                    }
                    Spacer(minLength:4)
                    Text(selected ? "ВЫБРАНО":owned ? "ВЫБРАТЬ":number(game.weaponCost(i))).font(.system(size:10,weight:.bold,design:.monospaced)).foregroundStyle(selected ? mint:amber)
                }
            }.buttonStyle(.plain).disabled(!owned && game.s.ore<game.weaponCost(i))
            if owned{
                HStack{Text("Уровень \(game.s.weaponLevels[i,default:0]+1)").font(.caption).foregroundStyle(.secondary);Spacer()
                    Button{game.upgradeWeapon(i)}label:{Text("+ Уровень · "+number(game.upgradeCost(i))).font(.caption.bold()).padding(8).background(mint.opacity(0.12),in:RoundedRectangle(cornerRadius:8)).foregroundStyle(mint)}.buttonStyle(.plain).disabled(game.s.ore<game.upgradeCost(i))
                }
            }
        }.padding(12).background(panel,in:RoundedRectangle(cornerRadius:15)).overlay(RoundedRectangle(cornerRadius:15).stroke(selected ? mint.opacity(0.5):.clear,lineWidth:1))
    }
    private var planet:some View {
        VStack(alignment:.leading,spacing:13){
            Text(game.world.name).font(.title.bold())
            Text(game.world.description).font(.subheadline).foregroundStyle(.secondary)
            VStack(alignment:.leading,spacing:9){
                Text("Биосфера · \(Int(game.terraformProgress))%").font(.headline).foregroundStyle(mint)
                ProgressView(value:game.terraformProgress/100).tint(mint)
                if game.terraformProgress>=100{action("Покинуть планету",true){showTravel=true}}
            }.padding(14).background(panel,in:RoundedRectangle(cornerRadius:15))
            ForEach(0..<4){i in
                let name=["Атмосфера","Гидросфера","Растительность","Фауна"][i],icon=["cloud.fill","drop.fill","leaf.fill","bird.fill"][i],c=game.terraformCost(i)
                VStack(alignment:.leading,spacing:9){
                    HStack{Image(systemName:icon).foregroundStyle(colors[i]);Text(name).font(.headline);Spacer();Text("\(Int(game.s.terraform[i]))%").font(.caption.monospacedDigit()).foregroundStyle(mint)}
                    ProgressView(value:game.s.terraform[i]/100).tint(colors[i])
                    if game.s.terraform[i]<100{
                        if i>0 && game.s.terraform[i-1]<25{Text("Предыдущий этап должен достигнуть 25%").font(.caption).foregroundStyle(amber)}
                        action("+5% · \(number(c)) металл / \(number(c*0.16)) энергия",game.canTerraform(i)){game.terraform(i)}
                    }
                }.padding(13).background(panel,in:RoundedRectangle(cornerRadius:15))
            }
            Text("Инфраструктура").font(.title2.bold())
            Text("Пассивная добыча +\(number(game.passiveOre))/с · энергия +\(number(game.passiveEnergy))/с").font(.caption).foregroundStyle(mint)
            ForEach(0..<4){i in
                HStack{
                    Image(systemName:["cpu.fill","magnet.fill","bolt.fill","antenna.radiowaves.left.and.right"][i]).font(.title2).foregroundStyle(colors[i]).frame(width:35)
                    VStack(alignment:.leading,spacing:4){
                        Text(["Дроны","Коллекторы","Реакторы","Сканеры"][i]).font(.subheadline.bold())
                        Text(["Офлайн-добыча","Бонус ресурсов +8%","Пассивная энергия","Шанс кристаллов"][i]).font(.caption2).foregroundStyle(.secondary)
                        Text("Уровень \(game.machineLevel(i))").font(.caption2).foregroundStyle(mint)
                    }
                    Spacer()
                    Button{game.buyMachine(i)}label:{Text(number(game.machineCost(i))).font(.subheadline.bold()).foregroundStyle(night).padding(10).background(mint,in:RoundedRectangle(cornerRadius:9))}.buttonStyle(.plain).disabled(game.s.ore<game.machineCost(i)).opacity(game.s.ore<game.machineCost(i) ? 0.4:1)
                }.padding(12).background(panel,in:RoundedRectangle(cornerRadius:14))
            }
        }
    }
    private var research:some View {
        VStack(alignment:.leading,spacing:11){
            HStack{Text("Исследования").font(.title2.bold());Spacer();Text("\(game.s.research.count)/80").foregroundStyle(blue).font(.headline.monospacedDigit())}
            Text("Ветки связаны. Некоторые технологии требуют развития соседних направлений.").font(.caption).foregroundStyle(.secondary)
            LazyVGrid(columns:[GridItem(.flexible()),GridItem(.flexible())],spacing:8){
                ForEach(0..<8){b in
                    Button{techBranch=b}label:{
                        HStack(spacing:7){Image(systemName:techIcons[b]).foregroundStyle(colors[b]);Text(techBranches[b]).font(.caption.bold()).lineLimit(1).minimumScaleFactor(0.65);Spacer(minLength:0);Text("\(game.branch(b))/10").font(.caption2).foregroundStyle(.secondary)}
                            .padding(10).background(techBranch==b ? colors[b].opacity(0.18):panel,in:RoundedRectangle(cornerRadius:11))
                    }.buttonStyle(.plain)
                }
            }
            ForEach(0..<10){i in
                let id=techBranch*10+i,done=game.s.research.contains(id),ready=game.canTech(id),missing=game.techRequires(id).filter{!game.s.research.contains($0)}
                VStack(spacing:4){
                    if i>0{Rectangle().fill(done ? mint:Color.gray.opacity(0.4)).frame(width:2,height:8)}
                    Button{game.buyTech(id)}label:{
                        HStack(alignment:.top,spacing:10){
                            Image(systemName:done ? "checkmark.circle.fill":missing.isEmpty ? techIcons[techBranch]:"lock.fill").foregroundStyle(done ? mint:colors[techBranch]).font(.title2).frame(width:30)
                            VStack(alignment:.leading,spacing:5){
                                Text(techNames[techBranch][i]).font(.subheadline.bold())
                                Text(["Урон +14%","Энергия +20%","Дроны +16%","Добыча +12%","Стоимость биосферы −6%","Стоимость климата −6%","Усиление реликвий","Эффективность перехода"][techBranch]).font(.caption).foregroundStyle(.secondary)
                                if !missing.isEmpty{Text("Связи: "+missing.map{techNames[$0/10][$0%10]}.joined(separator:", ")).font(.caption2).foregroundStyle(amber)}
                            }
                            Spacer(minLength:3)
                            if !done{Text(number(game.techCost(id))+" ⚡").font(.caption.bold()).foregroundStyle(ready ? amber:.secondary)}
                        }.padding(13).background(panel,in:RoundedRectangle(cornerRadius:13)).overlay(RoundedRectangle(cornerRadius:13).stroke(ready ? blue.opacity(0.5):.clear,lineWidth:1))
                    }.buttonStyle(.plain).disabled(!ready)
                }
            }
        }
    }
    private var archive:some View {
        VStack(alignment:.leading,spacing:13){
            Text("Галактический журнал").font(.title2.bold())
            HStack{
                resource("СБИТО","\(game.s.kills)","scope",mint)
                resource("СЕМЕНА","\(game.s.seeds)","leaf.fill",amber)
                resource("МИРЫ","\(game.s.world+8*game.s.sector)","globe",blue)
            }
            if !game.notice.isEmpty{Text(game.notice).font(.caption).foregroundStyle(mint)}
            Text("Экспедиции").font(.title3.bold())
            if let end=game.s.expeditionUntil{Text("Зонд в пути · \(max(0,Int(end.timeIntervalSinceNow))) с").foregroundStyle(blue).font(.subheadline.monospacedDigit())}
            ForEach(0..<4){i in
                let c=pow(3,Double(i))*200
                VStack(alignment:.leading,spacing:8){
                    Text(["Лунные руины","Пояс комет","Тёмный сектор","Реликтовая туманность"][i]).font(.headline)
                    Text("\(60+i*60) сек · \(number(c)) энергии · мир \(i+1)").font(.caption).foregroundStyle(.secondary)
                    action("Отправить зонд",game.s.expeditionUntil==nil && game.s.energy>=c && game.s.world>=i){game.launch(i)}
                }.padding(12).background(panel,in:RoundedRectangle(cornerRadius:14))
            }
            Text("Реликвии · \(game.s.relics.count)/12").font(.title3.bold())
            ForEach(0..<relicNames.count){i in
                HStack{Image(systemName:game.s.relics[i,default:0]>0 ? "sparkle":"lock.fill").foregroundStyle(lavender);Text(game.s.relics[i,default:0]>0 ? relicNames[i]:"Неизвестная реликвия").font(.subheadline);Spacer();Text("×\(game.s.relics[i,default:0])").font(.caption).foregroundStyle(.secondary)}.padding(9)
            }
            Text("Наследие миров").font(.title3.bold())
            ForEach(0..<3){i in
                HStack{
                    VStack(alignment:.leading,spacing:4){Text(["Звёздный импульс","Бесконечная добыча","Память космоса"][i]).font(.subheadline.bold());Text(["+20% урона","+25% добычи и офлайн-ресурсов","+1 час офлайн-прогресса"][i]).font(.caption).foregroundStyle(.secondary);Text("Ур. \(game.s.legacy[i,default:0])").font(.caption2).foregroundStyle(amber)}
                    Spacer();Button{game.upgradeLegacy(i)}label:{Text("\(game.legacyCost(i)) ♧").font(.headline).foregroundStyle(amber)}.buttonStyle(.plain).disabled(game.s.seeds<game.legacyCost(i))
                }.padding(12).background(panel,in:RoundedRectangle(cornerRadius:13))
            }
            Text("Контракты · \(game.s.missions.count)/40").font(.title3.bold())
            ForEach(0..<40){i in
                let target=game.missionTarget(i),current=game.missionValue(i),done=game.s.missions.contains(i)
                Button{game.claim(i)}label:{
                    VStack(alignment:.leading,spacing:6){
                        HStack{Text(["Уничтожение","Добыча","Научный прогресс","Новые миры"][i%4]+" \(i/4+1)").font(.subheadline.bold());Spacer();Text(done ? "Получено":"+\(2+i/4) ◈").font(.caption).foregroundStyle(lavender)}
                        Text(number(current)+" / "+number(target)).font(.caption2).foregroundStyle(.secondary)
                        ProgressView(value:min(1,current/target)).tint(mint)
                    }.padding(11).background(panel,in:RoundedRectangle(cornerRadius:13))
                }.buttonStyle(.plain).disabled(done || current<target)
            }
            Text("GENESIS 1.0 · автономная игра").font(.caption2).foregroundStyle(.secondary)
        }
    }
    private func action(_ title:String,_ enabled:Bool,_ work:@escaping ()->Void)->some View{
        Button(action:work){Text(title).font(.caption.bold()).frame(maxWidth:.infinity).padding(12).foregroundStyle(enabled ? night:.secondary).background(enabled ? mint:night,in:RoundedRectangle(cornerRadius:10))}.buttonStyle(.plain).disabled(!enabled)
    }
    private var nav:some View{
        HStack(spacing:2){
            ForEach(0..<5){i in
                Button{tab=i}label:{
                    VStack(spacing:5){Image(systemName:["scope","bolt.shield.fill","globe.americas.fill","point.3.connected.trianglepath.dotted","books.vertical.fill"][i]).font(.system(size:20,weight:.medium));Text(["Орбита","Арсенал","Планета","Наука","Журнал"][i]).font(.system(size:10,weight:.medium))}
                        .frame(maxWidth:.infinity).padding(.vertical,10).foregroundStyle(tab==i ? mint:.gray).background(tab==i ? mint.opacity(0.09):.clear,in:RoundedRectangle(cornerRadius:11))
                }.buttonStyle(.plain)
            }
        }.padding(.horizontal,10).padding(.top,7).padding(.bottom,4).background(night)
    }
}
