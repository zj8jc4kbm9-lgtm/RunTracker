import SwiftUI
import SpriteKit
private let ink=Color(hex:0x101923)
private let panel=Color(hex:0x1C2A39)
private let accent=Color(hex:0xF5CE78)
struct Home:View {
 @StateObject private var game=Career()
 @State private var tab=0
 @State private var court:Court?
 @State private var chosen=0
 var body:some View {
 VStack(spacing:0){
 if !game.s.started{selection}
 else if let f=game.fixture{match(f)}
 else{
 header
 ScrollView(showsIndicators:false){VStack(spacing:15){switch tab{case 0: dashboard;case 1: squad;case 2: market;default: league}}.padding(16)}
 navigation
 }
 }.frame(maxWidth:.infinity,maxHeight:.infinity).background(ink.ignoresSafeArea()).foregroundStyle(.white)
 .onChange(of:game.fixture?.moments){_,_ in court=nil}
 }
 private func crest(_ c:Club,_ size:CGFloat=52)->some View {
 ZStack{
 RoundedRectangle(cornerRadius:size*0.25).fill(Color(hex:c.color).gradient).rotationEffect(.degrees(8))
 RoundedRectangle(cornerRadius:size*0.25).strokeBorder(.white.opacity(0.35),lineWidth:1).rotationEffect(.degrees(8))
 Image(systemName:"basketball.fill").font(.system(size:size*0.37,weight:.medium)).foregroundStyle(.white.opacity(0.85)).offset(y:-size*0.12)
 Text(c.tag).font(.system(size:size*0.19,weight:.black,design:.monospaced)).offset(y:size*0.23)
 }.frame(width:size,height:size)
 }
 private var selection:some View {
 ScrollView {VStack(alignment:.leading,spacing:22){
 Text("WORLD\nBASKET\nCHAMPS").font(.system(size:47,weight:.black,design:.rounded)).tracking(-2).lineSpacing(-7).foregroundStyle(accent)
 Text("ТВОЯ КОМАНДА. ТВОЯ ИСТОРИЯ.").font(.system(size:11,weight:.heavy,design:.monospaced)).tracking(1)
 Text("Выбери клуб для начала карьеры").font(.title3.bold())
 ForEach(clubs){c in Button{chosen=c.id}label:{HStack(spacing:14){crest(c);VStack(alignment:.leading){Text(c.name).font(.headline);Text(c.city).font(.caption).foregroundStyle(.secondary)};Spacer();Text("\(c.power)").font(.title3.bold()).foregroundStyle(accent);if chosen==c.id{Image(systemName:"checkmark.circle.fill").foregroundStyle(accent)}}.padding(12).background(panel,in:RoundedRectangle(cornerRadius:15)).overlay(RoundedRectangle(cornerRadius:15).stroke(chosen==c.id ? accent:.clear,lineWidth:2))}.buttonStyle(.plain)}
 primary("Начать карьеру"){game.start(chosen)}
 }.padding(24)}
 }
 private var header:some View {
 HStack(spacing:12){crest(game.team,44);VStack(alignment:.leading,spacing:4){Text(game.team.name).font(.headline);Text("СЕЗОН \(game.s.season)  /  \(game.stage.uppercased())").font(.system(size:10,weight:.bold,design:.monospaced)).foregroundStyle(.secondary)};Spacer();VStack(alignment:.trailing){Text("$\(game.s.budget) тыс.").font(.subheadline.bold()).foregroundStyle(accent);Text("БЮДЖЕТ").font(.system(size:9,weight:.bold,design:.monospaced)).foregroundStyle(.secondary)}}.padding(16).background(panel.opacity(0.6))
 }
 private var dashboard:some View {
 VStack(alignment:.leading,spacing:15){
 Text("Карьера").font(.largeTitle.bold())
 HStack{metric("ПОБЕДЫ","\(game.s.wins[game.s.club])");metric("ПОРАЖЕНИЯ","\(game.s.losses[game.s.club])");metric("ТИТУЛЫ","\(game.s.trophies)")}
 VStack(spacing:18){
 Text("СЛЕДУЮЩИЙ МАТЧ").font(.system(size:10,weight:.heavy,design:.monospaced)).tracking(2).foregroundStyle(accent)
 HStack{VStack(spacing:9){crest(game.team,72);Text(game.team.tag).font(.title3.bold());Text("OVR \(game.strength)").font(.caption)};Spacer();Text("VS").font(.system(size:28,weight:.black,design:.rounded)).foregroundStyle(.white.opacity(0.35));Spacer();VStack(spacing:9){crest(clubs[game.next],72);Text(clubs[game.next].tag).font(.title3.bold());Text("OVR \(clubs[game.next].power)").font(.caption)}}
 primary("Играть матч"){game.begin()}
 Button("Быстрая симуляция"){game.simulate()}.font(.subheadline.bold()).foregroundStyle(accent)
 }.padding(20).background(LinearGradient(colors:[panel,Color(hex:0x25394A)],startPoint:.topLeading,endPoint:.bottomTrailing),in:RoundedRectangle(cornerRadius:22))
 if !game.notice.isEmpty{Text(game.notice).foregroundStyle(accent).font(.subheadline)}
 Text("Последние матчи").font(.title3.bold())
 if game.s.results.isEmpty{Text("Сезон только начинается").foregroundStyle(.secondary).font(.caption)}
 ForEach(game.s.results.prefix(6)){r in HStack{crest(clubs[r.opponent],35);Text(clubs[r.opponent].name).font(.subheadline);Spacer();Text("\(r.us) : \(r.them)").font(.headline.monospacedDigit());Text(r.us>r.them ? "W":"L").font(.caption.bold()).foregroundStyle(r.us>r.them ? .green:.red)}.padding(11).background(panel,in:RoundedRectangle(cornerRadius:13))}
 }
 }
 private var squad:some View {
 VStack(alignment:.leading,spacing:12){
 HStack{Text("Состав").font(.largeTitle.bold());Spacer();Text("OVR \(game.strength)").font(.headline).foregroundStyle(accent)}
 primary("Тренировка · $180 тыс."){game.train()}.disabled(game.s.budget<180)
 Text("СТАРТОВАЯ ПЯТЁРКА").font(.caption.bold()).foregroundStyle(accent)
 ForEach(Array(game.s.roster.enumerated()),id:\.element.id){i,a in
 if i==5{Text("СКАМЕЙКА").font(.caption.bold()).foregroundStyle(.secondary)}
 VStack(spacing:10){athlete(a);HStack{if i>=5{small("В основу"){game.promote(a)}};small("Контракт \(a.contract) г."){game.renew(a)};Spacer();small("Продать"){game.sell(a)}.disabled(game.s.roster.count<=5)}}.padding(12).background(panel,in:RoundedRectangle(cornerRadius:15))
 }
 }
 }
 private var market:some View {
 VStack(alignment:.leading,spacing:12){
 HStack{Text("Трансферы").font(.title.bold());Spacer();small("Обновить"){game.refreshMarket();game.save()}}
 ForEach(game.s.market){a in VStack(spacing:10){athlete(a);primary("Подписать · $\(a.price) тыс."){game.buy(a)}.disabled(game.s.budget<a.price || game.s.roster.count>=15)}.padding(12).background(panel,in:RoundedRectangle(cornerRadius:15))}
 }
 }
 private var league:some View {
 VStack(alignment:.leading,spacing:12){
 Text("Чемпионат").font(.largeTitle.bold())
 Text("Первые четыре клуба выходят в плей-офф.").font(.caption).foregroundStyle(.secondary)
 HStack{Text("КЛУБ");Spacer();Text("В");Text("П")}.font(.caption.bold()).foregroundStyle(.secondary)
 ForEach(Array(game.standings.enumerated()),id:\.element.id){i,c in HStack(spacing:10){Text("\(i+1)").font(.caption.monospacedDigit()).frame(width:22);crest(c,32);Text(c.name).font(.subheadline.bold());Spacer();Text("\(game.s.wins[c.id])").frame(width:24);Text("\(game.s.losses[c.id])").frame(width:24)}.font(.subheadline.monospacedDigit()).padding(10).background(c.id==game.s.club ? Color(hex:0x354A58):panel,in:RoundedRectangle(cornerRadius:11))}
 }
 }
 private func athlete(_ a:Athlete)->some View{
 HStack(spacing:11){ZStack{RoundedRectangle(cornerRadius:12).fill(Color(hex:game.team.color).opacity(0.3));Image(systemName:"person.fill").font(.title).foregroundStyle(.white.opacity(0.7))}.frame(width:48,height:55)
 VStack(alignment:.leading,spacing:5){Text(a.name).font(.subheadline.bold());Text(["PG","SG","SF","PF","C"][a.role]+" · \(a.age) лет · Пот. \(a.potential)").font(.caption2).foregroundStyle(.secondary);ProgressView(value:Double(a.energy)/100).tint(.green).frame(width:100)}
 Spacer();Text("\(a.rating)").font(.system(size:25,weight:.heavy,design:.rounded)).foregroundStyle(accent)}
 }
 private func match(_ f:Fixture)->some View{
 VStack(spacing:8){
 HStack{crest(game.team,38);Text("\(f.us)").font(.system(size:34,weight:.black,design:.rounded));Spacer();VStack{Text("4-я ЧЕТВЕРТЬ").font(.caption2.bold());Text("ЭПИЗОД \(f.moments+1)/6").font(.caption2).foregroundStyle(accent)};Spacer();Text("\(f.them)").font(.system(size:34,weight:.black,design:.rounded));crest(clubs[f.opponent],38)}.padding(12)
 Text(f.possession ? "Владение: двигай игрока касанием, удерживай бросок до зелёной зоны.":"Защита: приблизься к игроку с мячом и нажми перехват.").font(.caption).foregroundStyle(.secondary).padding(.horizontal,16)
 if let court {SpriteView(scene:court,preferredFramesPerSecond:60,options:[.ignoresSiblingOrder]).clipShape(RoundedRectangle(cornerRadius:15)).padding(.horizontal,8)}
 else {Spacer();ProgressView().onAppear{court=Court(home:game.team,away:clubs[f.opponent],offense:f.possession,strength:game.strength){p,ok in game.moment(p,ok)}};Spacer()}
 Button("Симулировать остаток"){game.simulate();court=nil}.font(.caption.bold()).foregroundStyle(accent).padding(10)
 }.frame(maxHeight:.infinity)
 }
 private func metric(_ title:String,_ value:String)->some View{VStack(spacing:8){Text(value).font(.system(size:29,weight:.heavy,design:.rounded));Text(title).font(.system(size:9,weight:.bold,design:.monospaced)).foregroundStyle(.secondary)}.frame(maxWidth:.infinity).padding(.vertical,15).background(panel,in:RoundedRectangle(cornerRadius:15))}
 private func primary(_ title:String,_ action:@escaping()->Void)->some View{Button(action:action){Text(title).font(.headline.bold()).frame(maxWidth:.infinity).padding(15).foregroundStyle(ink).background(accent,in:RoundedRectangle(cornerRadius:13))}.buttonStyle(.plain)}
 private func small(_ title:String,_ action:@escaping()->Void)->some View{Button(action:action){Text(title).font(.caption.bold()).foregroundStyle(accent).padding(8).background(ink,in:RoundedRectangle(cornerRadius:8))}.buttonStyle(.plain)}
 private var navigation:some View{HStack(spacing:4){ForEach(0..<4){i in Button{tab=i}label:{VStack(spacing:6){Image(systemName:["house.fill","person.3.fill","arrow.left.arrow.right","trophy.fill"][i]).font(.system(size:21));Text(["Карьера","Состав","Рынок","Лига"][i]).font(.caption2.bold())}.frame(maxWidth:.infinity).padding(.vertical,12).foregroundStyle(tab==i ? accent:.gray)}.buttonStyle(.plain)}}.padding(.horizontal,10).background(panel)}
}
