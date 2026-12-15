import SwiftUI
import SpriteKit
import UIKit

@MainActor final class Court:SKScene {
 let home:Club;let away:Club;let offense:Bool;let strength:Int;let done:(Int,Bool)->Void
 private var players:[SKNode]=[];private var opponents:[SKNode]=[]
 private var ball=SKNode();private var selected=0;private var elapsed=0.0;private var last=0.0
 private var finished=false;private var shooting=false;private var clock:SKLabelNode!
 private var prompt:SKLabelNode!;private var meter:SKNode!;private var aim:CGPoint?
 private var possession=0;private var chargeStart:Double?;private var shotElapsed=0.0
 private let hoop=CGPoint(x:195,y:522)
 init(home:Club,away:Club,offense:Bool,strength:Int,done:@escaping(Int,Bool)->Void){
 self.home=home;self.away=away;self.offense=offense;self.strength=strength;self.done=done
 super.init(size:CGSize(width:390,height:650));scaleMode = .aspectFit;backgroundColor=UIColor(hex:0x101923)
 build()
 }
 required init?(coder:NSCoder){fatalError()}
 private func rect(_ x:CGFloat,_ y:CGFloat,_ w:CGFloat,_ h:CGFloat,_ color:UInt32,_ z:CGFloat=0)->SKSpriteNode{
 let n=SKSpriteNode(color:UIColor(hex:color),size:CGSize(width:w,height:h));n.position=CGPoint(x:x,y:y);n.zPosition=z;addChild(n);return n
 }
 private func line(_ p:[CGPoint],_ color:UInt32,_ width:CGFloat=1.5){
 guard let first=p.first else{return};let path=CGMutablePath();path.move(to:first);for v in p.dropFirst(){path.addLine(to:v)}
 let n=SKShapeNode(path:path);n.strokeColor=UIColor(hex:color);n.lineWidth=width;n.zPosition=2;addChild(n)
 }
 private func arc(_ center:CGPoint,_ radius:CGFloat,_ start:CGFloat,_ end:CGFloat,_ color:UInt32){
 let p=CGMutablePath();p.addArc(center:center,radius:radius,startAngle:start,endAngle:end,clockwise:false)
 let n=SKShapeNode(path:p);n.strokeColor=UIColor(hex:color);n.lineWidth=1.5;n.zPosition=2;addChild(n)
 }
 private func label(_ text:String,_ size:CGFloat,_ x:CGFloat,_ y:CGFloat,_ color:UInt32=0xFFFFFF)->SKLabelNode{
 let n=SKLabelNode(fontNamed:"AvenirNext-DemiBold");n.text=text;n.fontSize=size;n.fontColor=UIColor(hex:color);n.position=CGPoint(x:x,y:y);n.zPosition=30;addChild(n);return n
 }
 private func build(){
 // Arena and layered parquet, with alternating boards and subtle grain.
 for row in 0..<38 {for col in 0..<10 {
 let c:[UInt32]=[0xC9965C,0xD6A36B,0xD0A16B,0xC58F56,0xDCAE79]
 let x=CGFloat(col)*36+33,y=CGFloat(row)*12+78
 _=rect(x,y,35.6,11.8,c[(row*7+col*3)%c.count])
 if (row+col)%3==0{_=rect(x-7,y+2,12,0.55,0xBC8B58,1)}
 }}
 _=rect(195,590,390,110,0x172636)
 for i in 0..<95{
 let x=CGFloat((i*73)%382+4),y=CGFloat(557+(i*19)%72)
 _=rect(x,y,5,7,[0x536273,0x9E9B99,0x354A61,0xC18F65,0x697A8A][i%5],1)
 }
 _=rect(195,546,390,8,0x354557,3)
 _=rect(195,491,105,95,home.color,1).alpha=0.57
 let white:UInt32=0xFFF1D6
 line([CGPoint(x:15,y:78),CGPoint(x:375,y:78),CGPoint(x:375,y:529),CGPoint(x:15,y:529),CGPoint(x:15,y:78)],white,2)
 line([CGPoint(x:142,y:529),CGPoint(x:142,y:444),CGPoint(x:248,y:444),CGPoint(x:248,y:529)],white)
 arc(CGPoint(x:195,y:444),53,.pi,2 * .pi,white)
 arc(hoop,147,.pi,2 * .pi,white)
 line([CGPoint(x:48,y:529),CGPoint(x:48,y:522)],white);line([CGPoint(x:342,y:529),CGPoint(x:342,y:522)],white)
 arc(CGPoint(x:195,y:78),46,0,.pi,white)
 _=rect(195,535,66,7,0x253C50,5);_=rect(195,539,58,4,0xF5F5E9,6)
 let rim=SKShapeNode(ellipseOf:CGSize(width:23,height:13));rim.position=hoop;rim.strokeColor=UIColor(hex:0xF36D30);rim.lineWidth=3;rim.zPosition=9;addChild(rim)
 for i in 0..<5{line([CGPoint(x:185+CGFloat(i)*5,y:520),CGPoint(x:190+CGFloat(i)*2.5,y:510)],0xF5E6CC,0.8)}
 let positions=[CGPoint(x:195,y:260),CGPoint(x:72,y:350),CGPoint(x:318,y:350),CGPoint(x:126,y:438),CGPoint(x:265,y:438)]
 for i in 0..<5{
 let p=person(home,i);p.position=positions[i];addChild(p);players.append(p)
 let q=person(away,i);q.position=CGPoint(x:positions[i].x+CGFloat(i%2==0 ? 13:-13),y:positions[i].y+42);addChild(q);opponents.append(q)
 }
 ball=SKNode();let b=SKShapeNode(circleOfRadius:6);b.fillColor=UIColor(hex:0xEF8939);b.strokeColor=UIColor(hex:0x59351E);b.lineWidth=1.2;ball.addChild(b)
 let seam=SKShapeNode(rectOf:CGSize(width:1,height:11));seam.fillColor=UIColor(hex:0x59351E);seam.strokeColor = .clear;ball.addChild(seam);ball.zPosition=25;addChild(ball)
 clock=label("24",27,195,607,0xF2CB71)
 prompt=label(offense ? "АТАКА":"ЗАЩИТА",17,195,574,0xF8F3DE)
 _=rect(195,36,390,72,0x111C29,20)
 _=label("ПАС",13,66,31);_=label(offense ? "БРОСОК":"ПЕРЕХВАТ",13,195,31);_=label("ИГРОК",13,324,31)
 for x in [CGFloat(130),260]{_=rect(x,36,1,44,0x344656,21)}
 meter=SKNode();meter.position=CGPoint(x:195,y:554);meter.zPosition=31;addChild(meter)
 updateBall()
 }
 private func person(_ club:Club,_ i:Int)->SKNode{
 // Original 16x24 pixel character drawn at 2x scale. Separate limbs animate while moving.
 let n=SKNode();let shadow=SKShapeNode(ellipseOf:CGSize(width:28,height:10));shadow.fillColor=UIColor.black.withAlphaComponent(0.23);shadow.strokeColor = .clear;shadow.position.y = -10;n.addChild(shadow)
 let skin:[UInt32]=[0xB67A51,0x774A35,0xE2B18B,0x96603E,0xC58E66]
 let px:CGFloat=2
 func pixel(_ x:Int,_ y:Int,_ w:Int,_ h:Int,_ c:UInt32,_ name:String?=nil)->SKSpriteNode{
 let q=SKSpriteNode(color:UIColor(hex:c),size:CGSize(width:CGFloat(w)*px,height:CGFloat(h)*px));q.position=CGPoint(x:CGFloat(x)*px,y:CGFloat(y)*px);q.name=name;n.addChild(q);return q
 }
 _=pixel(-3,-8,3,7,0x192331,"left");_=pixel(3,-8,3,7,0x192331,"right")
 _=pixel(-3,-12,4,2,0xF4EEE5,"shoeL");_=pixel(3,-12,4,2,0xF4EEE5,"shoeR")
 _=pixel(0,-3,9,5,club.color);_=pixel(0,2,10,8,club.color)
 _=pixel(-5,2,2,7,skin[i%5],"armL");_=pixel(5,2,2,7,skin[i%5],"armR")
 _=pixel(0,5,6,2,0xF2F1E9);_=pixel(0,9,6,6,skin[i%5]);_=pixel(0,12,7,3,0x302725)
 _=pixel(-2,9,1,1,0x322622);_=pixel(2,9,1,1,0x322622)
 let num=SKLabelNode(fontNamed:"Menlo-Bold");num.text=String(i+4);num.fontSize=8;num.position=CGPoint(x:0,y:-1);num.fontColor = .white;n.addChild(num)
 let ring=SKShapeNode(ellipseOf:CGSize(width:31,height:13));ring.name="selection";ring.position.y = -10;ring.strokeColor=UIColor(hex:0xF9E477);ring.lineWidth=2;ring.fillColor = .clear;ring.alpha=0;n.addChild(ring)
 n.zPosition=10;return n
 }
 private func updateBall(){
 for (i,p) in players.enumerated(){p.childNode(withName:"selection")?.alpha=i==selected ? 1:0}
 let owner=offense ? players[selected]:opponents[possession]
 ball.position=CGPoint(x:owner.position.x+13,y:owner.position.y+2)
 }
 private func move(_ n:SKNode,_ target:CGPoint,_ speed:CGFloat,_ dt:Double){
 let dx=target.x-n.position.x,dy=target.y-n.position.y,d=hypot(dx,dy)
 guard d>1 else{return};let step=min(d,speed*CGFloat(dt));n.position.x+=dx/d*step;n.position.y+=dy/d*step
 }
 override func update(_ time:TimeInterval){
 let dt=min(0.05,max(0,last==0 ? 0:time-last));last=time
 guard !finished else{return}
 elapsed+=dt;clock.text=String(max(0,24-Int(elapsed)))
 if !shooting{
 if let aim{move(players[selected],aim,115,dt)}
 for i in 0..<5{
 let p=players[i],q=opponents[i]
 if offense{move(q,CGPoint(x:p.position.x,y:min(504,p.position.y+31)),65,dt)}
 else{
 let target=CGPoint(x:CGFloat(70+i*60)+sin(CGFloat(elapsed*0.8+Double(i)))*42,y:CGFloat(275+i%2*95)+CGFloat(elapsed)*4)
 move(q,target,45,dt)
 if i != selected{move(p,CGPoint(x:q.position.x,y:q.position.y-33),65,dt)}
 }
 let swing=sin(CGFloat(elapsed*11+Double(i)))*2
 p.childNode(withName:"left")?.position.y = -16+swing
 p.childNode(withName:"right")?.position.y = -16-swing
 p.zPosition=15-p.position.y/650
 q.zPosition=15-q.position.y/650
 }
 updateBall();ball.position.y+=abs(sin(CGFloat(elapsed*13)))*8
 }
 if let start=chargeStart{drawMeter(min(1,(elapsed-start)/1.15))}
 if !offense && elapsed>10 && !shooting{enemyShot()}
 if elapsed>=24 && !shooting{complete(0,false,"ВРЕМЯ ВЫШЛО")}
 }
 private func drawMeter(_ value:Double){
 meter.removeAllChildren()
 let bg=SKSpriteNode(color:UIColor(hex:0x26374A),size:CGSize(width:130,height:7));meter.addChild(bg)
 let zone=SKSpriteNode(color:UIColor(hex:0x5DDB98),size:CGSize(width:25,height:7));zone.position.x=30;meter.addChild(zone)
 let cursor=SKSpriteNode(color:.white,size:CGSize(width:4,height:13));cursor.position.x=CGFloat(-65+130*value);meter.addChild(cursor)
 }
 private func pass(){
 if offense{let old=ball.position;selected=(selected+1)%5;let target=players[selected].position;ball.position=old;shooting=true;ball.run(.move(to:target,duration:0.22)){[weak self] in self?.shooting=false}}
 else{selected=(selected+1)%5}
 }
 private func shoot(_ timing:Double){
 guard !shooting,!finished else{return}
 let p=players[selected].position;let d=hypot(p.x-hoop.x,p.y-hoop.y)
 let points=d>147 ? 3:2
 let defender=opponents.map{hypot($0.position.x-p.x,$0.position.y-p.y)}.min() ?? 50
 let chance=max(0.12,min(0.94,0.85-Double(d)/650-abs(timing-0.73)*0.72+Double(strength-75)*0.007+(defender>35 ? 0.1:-0.07)))
 let success=Double.random(in:0...1)<chance
 animateShot(from:p,success:success){[weak self] in self?.complete(success ? points:0,success,success ? "+\(points) ОЧКА":"ПРОМАХ")}
 }
 private func enemyShot(){
 let p=opponents[possession].position
 let defender=players.map{hypot($0.position.x-p.x,$0.position.y-p.y)}.min() ?? 60
 let success=Double.random(in:0...1)<(defender<35 ? 0.32:0.72)
 animateShot(from:p,success:success){[weak self] in self?.complete(0,!success,success ? "СОПЕРНИК ЗАБИЛ":"ОТЛИЧНАЯ ЗАЩИТА")}
 }
 private func animateShot(from p:CGPoint,success:Bool,completion:@escaping()->Void){
 shooting=true;chargeStart=nil;meter.removeAllChildren()
 let end=CGPoint(x:hoop.x+(success ? 0:28),y:hoop.y)
 let path=CGMutablePath();path.move(to:p);path.addQuadCurve(to:end,control:CGPoint(x:(p.x+end.x)/2,y:max(p.y,end.y)+100))
 ball.position=p
 ball.run(.sequence([.follow(path,asOffset:false,orientToPath:false,duration:0.72),.wait(forDuration:0.18)]),completion:completion)
 }
 private func complete(_ points:Int,_ success:Bool,_ text:String){
 guard !finished else{return};finished=true;prompt.text=text;prompt.fontColor=UIColor(hex:success ? 0x7EF1AF:0xF5A38A)
 UIImpactFeedbackGenerator(style:success ? .medium:.soft).impactOccurred()
 run(.sequence([.wait(forDuration:0.9),.run{[weak self] in self?.done(points,success)}]))
 }
 override func touchesBegan(_ touches:Set<UITouch>,with event:UIEvent?){
 guard let p=touches.first?.location(in:self),!shooting,!finished else{return}
 if p.y<72{
 if p.x<130{pass()}else if p.x>260{selected=(selected+1)%5;updateBall()}
 else if offense{chargeStart=elapsed;drawMeter(0)}
 else{let q=opponents[possession].position,a=players[selected].position;let success=hypot(q.x-a.x,q.y-a.y)<55; if success{complete(0,true,"ПЕРЕХВАТ")}else{prompt.text="БЛИЖЕ К СОПЕРНИКУ"}}
 }else{aim=CGPoint(x:min(365,max(25,p.x)),y:min(505,max(100,p.y)))}
 }
 override func touchesMoved(_ touches:Set<UITouch>,with event:UIEvent?){if let p=touches.first?.location(in:self),p.y>72,chargeStart==nil{aim=CGPoint(x:min(365,max(25,p.x)),y:min(505,max(100,p.y)))}}
 override func touchesEnded(_ touches:Set<UITouch>,with event:UIEvent?){if let start=chargeStart{let timing=min(1,(elapsed-start)/1.15);chargeStart=nil;shoot(timing)}}
}
extension UIColor{convenience init(hex:UInt32){self.init(red:CGFloat((hex>>16)&255)/255,green:CGFloat((hex>>8)&255)/255,blue:CGFloat(hex&255)/255,alpha:1)}}
