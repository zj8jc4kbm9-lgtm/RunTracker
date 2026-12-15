import Foundation
struct NBARecord: Codable {
 let team:Int;let name:String;let age:Int;let role:Int;let height:Int;let rating:Int;let potential:Int;let contract:Int;let shooting:Int;let three:Int;let speed:Int;let defense:Int;let passing:Int;let rebound:Int
 func athlete()->Athlete {
 var a=Athlete(name:name,role:role,age:age,rating:rating,potential:potential,contract:contract)
 a.height=height;a.shooting=shooting;a.three=three;a.speed=speed;a.defense=defense;a.passing=passing;a.rebound=rebound
 return a
 }
}
enum NBAData {
 static let records:[NBARecord] = {
 guard let url=Bundle.main.url(forResource:"rosters",withExtension:"json"),let data=try? Data(contentsOf:url),let rows=try? JSONDecoder().decode([NBARecord].self,from:data) else{return []}
 return rows
 }()
 static func roster(_ club:Int)->[Athlete] {records.filter{$0.team==club}.sorted{$0.rating>$1.rating}.prefix(15).map{$0.athlete()}}
 static func market(excluding:[Athlete],club:Int,season:Int)->[Athlete] {
 let names=Set(excluding.map(\.name))
 return records.filter{$0.team != club && !names.contains($0.name)}.shuffled().prefix(12).map{$0.athlete()}
 }
}
