import SwiftUI
import Foundation
struct Club:Identifiable {
 let id:Int;let name:String;let city:String;let tag:String;let color:UInt32;let power:Int
}
let clubs:[Club] = [
.init(id:0,name:"Atlanta Hawks",city:"Atlanta",tag:"ATL",color:0xe03a3e,power:79),
.init(id:1,name:"Boston Celtics",city:"Boston",tag:"BOS",color:0x7a33,power:87),
.init(id:2,name:"Brooklyn Nets",city:"Brooklyn",tag:"BKN",color:0x555555,power:74),
.init(id:3,name:"Charlotte Hornets",city:"Charlotte",tag:"CHA",color:0x788c,power:76),
.init(id:4,name:"Chicago Bulls",city:"Chicago",tag:"CHI",color:0xce1141,power:79),
.init(id:5,name:"Cleveland Cavaliers",city:"Cleveland",tag:"CLE",color:0x860038,power:88),
.init(id:6,name:"Dallas Mavericks",city:"Dallas",tag:"DAL",color:0x538c,power:84),
.init(id:7,name:"Denver Nuggets",city:"Denver",tag:"DEN",color:0xfec524,power:90),
.init(id:8,name:"Detroit Pistons",city:"Detroit",tag:"DET",color:0xc8102e,power:84),
.init(id:9,name:"Golden State Warriors",city:"San Francisco",tag:"GSW",color:0x1d428a,power:84),
.init(id:10,name:"Houston Rockets",city:"Houston",tag:"HOU",color:0xce1141,power:86),
.init(id:11,name:"Indiana Pacers",city:"Indianapolis",tag:"IND",color:0xfdbb30,power:84),
.init(id:12,name:"Los Angeles Clippers",city:"Los Angeles",tag:"LAC",color:0xc8102e,power:81),
.init(id:13,name:"Los Angeles Lakers",city:"Los Angeles",tag:"LAL",color:0x552583,power:89),
.init(id:14,name:"Memphis Grizzlies",city:"Memphis",tag:"MEM",color:0x5d76a9,power:80),
.init(id:15,name:"Miami Heat",city:"Miami",tag:"MIA",color:0x98002e,power:81),
.init(id:16,name:"Milwaukee Bucks",city:"Milwaukee",tag:"MIL",color:0x471b,power:86),
.init(id:17,name:"Minnesota Timberwolves",city:"Minneapolis",tag:"MIN",color:0x236192,power:86),
.init(id:18,name:"New Orleans Pelicans",city:"New Orleans",tag:"NOP",color:0x85714d,power:77),
.init(id:19,name:"New York Knicks",city:"New York",tag:"NYK",color:0xf58426,power:91),
.init(id:20,name:"Oklahoma City Thunder",city:"Oklahoma City",tag:"OKC",color:0x7ac1,power:93),
.init(id:21,name:"Orlando Magic",city:"Orlando",tag:"ORL",color:0x77c0,power:84),
.init(id:22,name:"Philadelphia 76ers",city:"Philadelphia",tag:"PHI",color:0x6bb6,power:83),
.init(id:23,name:"Phoenix Suns",city:"Phoenix",tag:"PHX",color:0xe56020,power:80),
.init(id:24,name:"Portland Trail Blazers",city:"Portland",tag:"POR",color:0xe03a3e,power:76),
.init(id:25,name:"Sacramento Kings",city:"Sacramento",tag:"SAC",color:0x5a2d81,power:80),
.init(id:26,name:"San Antonio Spurs",city:"San Antonio",tag:"SAS",color:0x8b99a3,power:89),
.init(id:27,name:"Toronto Raptors",city:"Toronto",tag:"TOR",color:0xce1141,power:78),
.init(id:28,name:"Utah Jazz",city:"Salt Lake City",tag:"UTA",color:0x6c4ab6,power:75),
.init(id:29,name:"Washington Wizards",city:"Washington",tag:"WAS",color:0x2b5c,power:73)]
let firstNames=["James","Marcus","Jayden","Andre","Darius","Malik","Isaiah","Noah","Luka","Theo","Ethan","Jordan","Victor","Jalen","Tyler","Chris","Aaron","Nico","Dante","Owen"]
let lastNames=["Carter","Reed","Walker","Brooks","Hayes","Cole","Mitchell","Miller","Parker","Young","Bennett","King","Wright","Scott","Green","Hill","Stone","Lewis","Foster","Banks"]
struct Athlete:Identifiable,Codable {
 var id=UUID();var name:String;var role:Int;var age:Int;var rating:Int;var potential:Int;var energy:Int=100;var contract:Int=3;var height:Int=198;var shooting:Int=70;var three:Int=70;var speed:Int=70;var defense:Int=70;var passing:Int=70;var rebound:Int=70
 var price:Int { max(100,Int(pow(Double(max(40,rating)-35),2)*2.1)) }
 static func make(_ role:Int,_ power:Int)->Athlete {
 let rating=max(48,min(96,power+Int.random(in:-9...6)))
 let age=Int.random(in:19...33)
 return Athlete(name:firstNames.randomElement()!+" "+lastNames.randomElement()!,role:role,age:age,rating:rating,potential:min(98,rating+Int.random(in:2...(age<24 ? 15:5))))
 }
}
struct Result:Codable,Identifiable {var id=UUID();var opponent:Int;var us:Int;var them:Int;var season:Int}
struct CareerSave:Codable {
 var club=0;var season=1;var round=0;var budget=4500;var roster:[Athlete]=[];var market:[Athlete]=[];var wins=[Int](repeating:0,count:30);var losses=[Int](repeating:0,count:30);var results:[Result]=[];var trophies=0;var tactic=0;var started=false;var training=0;var playoffRound=0;var champion=false
}
struct Fixture {let opponent:Int;var us:Int;var them:Int;var moments:Int=0;var possession=true}
@MainActor final class Career:ObservableObject {
 @Published var s=CareerSave()
 @Published var fixture:Fixture?
 @Published var notice=""
 let key="basket.career.1"
 init(){if let d=UserDefaults.standard.data(forKey:key),let v=try? JSONDecoder().decode(CareerSave.self,from:d){s=v}}
 var team:Club {clubs[s.club]}
 var strength:Int {let players=s.roster.prefix(5);return players.isEmpty ? team.power : players.reduce(0){$0+$1.rating-max(0,70-$1.energy)/5}/players.count}
 var opponents:[Int] {let list=clubs.map(\.id).filter{$0 != s.club};return list+Array(list.reversed())+Array(list.prefix(24))}
 var standings:[Club] {clubs.sorted{a,b in s.wins[a.id]==s.wins[b.id] ? a.power>b.power:s.wins[a.id]>s.wins[b.id]}}
 var next:Int {if s.round<82{return opponents[s.round]};let other=standings.filter{$0.id != s.club};return other[min(max(0,2-s.playoffRound),other.count-1)].id}
 var stage:String {s.round<82 ? "Тур \(s.round+1) / 82": ["Полуфинал","Финал","Финал завершён"][min(2,s.playoffRound)]}
 func start(_ club:Int){s=CareerSave();s.club=club;s.started=true;s.roster=NBAData.roster(club);if s.roster.count<5 {s.roster=(0..<9).map{Athlete.make($0%5,clubs[club].power)}};refreshMarket();save()}
 func refreshMarket(){s.market=NBAData.market(excluding:s.roster,club:s.club,season:s.season)}
 func begin(){
 guard fixture==nil else{return}
 if s.round>=82 && (s.playoffRound>=2 || !standings.prefix(4).contains(where:{$0.id==s.club}) || (s.playoffRound==1 && !s.champion)){newSeason();return}
 let opponent=next
 let delta=(strength-clubs[opponent].power)/3
 fixture=Fixture(opponent:opponent,us:70+Int.random(in:0...15)+delta,them:70+Int.random(in:0...15),possession:true)
 }
 func moment(_ points:Int,_ success:Bool){
 guard var f=fixture else{return}
 if f.possession {f.us+=points;if !success{f.them+=Int.random(in:0...2)}}else{if !success{f.them+=2}else{f.us+=Int.random(in:0...1)}}
 f.moments+=1;f.possession.toggle()
 if f.moments>=6{if f.us==f.them{f.us+=Int.random(in:0...1);if f.us==f.them{f.them+=1}};finish(f)}else{fixture=f}
 }
 func simulate(){if fixture==nil{begin()};guard var f=fixture else{return};f.us+=Int.random(in:6...15)+max(0,(strength-75)/3);f.them+=Int.random(in:6...15);if f.us==f.them{f.us+=1};finish(f)}
 func finish(_ f:Fixture){
 let win=f.us>f.them
 s.results.insert(Result(opponent:f.opponent,us:f.us,them:f.them,season:s.season),at:0)
 if s.round<82 {
 s.wins[win ? s.club:f.opponent]+=1;s.losses[win ? f.opponent:s.club]+=1
 var rest=clubs.map(\.id).filter{$0 != s.club && $0 != f.opponent}.shuffled()
 while rest.count>=2 {let a=rest.removeLast(),b=rest.removeLast();let w=Int.random(in:0...100)<50+(clubs[a].power-clubs[b].power) ? a:b;s.wins[w]+=1;s.losses[w==a ? b:a]+=1}
 s.round+=1
 }else{s.playoffRound+=1;s.champion=win;if win && s.playoffRound==2{s.trophies+=1;s.budget+=5000}}
 s.budget+=win ? 320:180
 for i in s.roster.indices{s.roster[i].energy=max(45,s.roster[i].energy-(i<5 ? 7:2)+4);if s.roster[i].age<26 && s.roster[i].rating<s.roster[i].potential && Int.random(in:0...10)==0{s.roster[i].rating+=1}}
 notice=win ? "Победа! +320 тыс.":"Матч завершён +180 тыс.";fixture=nil;save()
 }
 func newSeason(){
 s.season+=1;s.round=0;s.playoffRound=0;s.champion=false;s.wins=Array(repeating:0,count:30);s.losses=Array(repeating:0,count:30);s.training=0
 for i in s.roster.indices {s.roster[i].age+=1;s.roster[i].contract-=1;s.roster[i].energy=100;if s.roster[i].age>33{s.roster[i].rating=max(48,s.roster[i].rating-2)}}
 s.roster.removeAll{$0.contract<=0};while s.roster.count<8{s.roster.append(Athlete.make(s.roster.count%5,65))}
 s.budget+=1200;refreshMarket();save()
 }
 func buy(_ a:Athlete){guard s.budget>=a.price,s.roster.count<15 else{return};s.budget-=a.price;s.roster.append(a);s.market.removeAll{$0.id==a.id};save()}
 func sell(_ a:Athlete){guard s.roster.count>5 else{return};s.budget+=a.price*3/4;s.roster.removeAll{$0.id==a.id};save()}
 func promote(_ a:Athlete){guard let i=s.roster.firstIndex(where:{$0.id==a.id}) else{return};let p=s.roster.remove(at:i);s.roster.insert(p,at:0);save()}
 func renew(_ a:Athlete){guard s.budget>=250,let i=s.roster.firstIndex(where:{$0.id==a.id}) else{return};s.budget-=250;s.roster[i].contract=3;save()}
 func train(){guard s.budget>=180 else{return};s.budget-=180;s.training+=1;for i in s.roster.indices{s.roster[i].energy=min(100,s.roster[i].energy+15);if s.roster[i].rating<s.roster[i].potential && Int.random(in:0...4)==0{s.roster[i].rating+=1}};save()}
 func save(){if let d=try? JSONEncoder().encode(s){UserDefaults.standard.set(d,forKey:key)}}
}
extension Color {init(hex:UInt32){self.init(red:Double((hex>>16)&255)/255,green:Double((hex>>8)&255)/255,blue:Double(hex&255)/255)}}
