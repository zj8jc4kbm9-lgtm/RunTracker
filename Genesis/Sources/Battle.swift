import SwiftUI
import SpriteKit
import UIKit

@MainActor final class Battle:SKScene {
    weak var game:Genesis?
    private var rocks:[Rock]=[]
    private var shots:[Shot]=[]
    private var landscape=SKNode()
    private var cannon=SKNode()
    private var sky=SKNode()
    private var last:TimeInterval=0
    private var spawn:TimeInterval=0
    private var fire:TimeInterval=0
    private var held=false
    private var aim=CGPoint(x:195,y:280)
    private var worldID = -1
    private var growth = -1
    private var hits=0
    private var stars:[SKNode]=[]
    private let W:CGFloat=390
    private let H:CGFloat=440
    private struct Rock {
        let node:SKNode
        var hp:Double
        let maxHP:Double
        var dx:CGFloat
        var dy:CGFloat
        let radius:CGFloat
        let value:Double
        let rare:Bool
        let boss:Bool
        var slow:Double=1
    }
    private struct Shot {
        let node:SKNode
        var dx:CGFloat
        var dy:CGFloat
        let kind:Int
        let damage:Double
        var life:Double
        var pierce:Int
    }
    init(game:Genesis){
        self.game=game
        super.init(size:CGSize(width:390,height:440))
        scaleMode = .aspectFill
        backgroundColor=UIColor(red:0.018,green:0.027,blue:0.065,alpha:1)
        anchorPoint = .zero
        makeSky()
        addChild(landscape);addChild(cannon)
        makeCannon()
    }
    required init?(coder:NSCoder){fatalError("init(coder:) has not been implemented")}
    private func dot(_ p:CGPoint,_ radius:CGFloat,_ color:UIColor)->SKShapeNode{
        let n=SKShapeNode(circleOfRadius:radius);n.position=p;n.fillColor=color;n.strokeColor = .clear;return n
    }
    private func makeSky(){
        addChild(sky);sky.zPosition = -20
        let renderer=UIGraphicsImageRenderer(size:CGSize(width:390,height:440))
        let img=renderer.image{ ctx in
            let cg=ctx.cgContext
            let colors=[UIColor(red:0.025,green:0.028,blue:0.075,alpha:1).cgColor,UIColor(red:0.08,green:0.12,blue:0.23,alpha:1).cgColor]
            if let g=CGGradient(colorsSpace:CGColorSpaceCreateDeviceRGB(),colors:colors as CFArray,locations:[0,1]){
                cg.drawLinearGradient(g,start:CGPoint(x:0,y:0),end:CGPoint(x:280,y:440),options:[])
            }
            for i in 0..<4200 {
                let x=CGFloat((i*97)%390),y=CGFloat((i*181)%440)
                let f=sin(x*0.015+y*0.019)+cos(y*0.025-x*0.009)
                if f>0.6 {UIColor(red:0.25,green:0.18,blue:0.5,alpha:0.035).setFill();cg.fillEllipse(in:CGRect(x:x,y:y,width:15,height:9))}
            }
        }
        let bg=SKSpriteNode(texture:SKTexture(image:img),size:size);bg.position=CGPoint(x:195,y:220);sky.addChild(bg)
        for i in 0..<150 {
            let x=CGFloat((i*127+43)%390),y=CGFloat((i*89+13)%440)
            let n=dot(CGPoint(x:x,y:y),CGFloat(i%4==0 ? 1.15:0.55),UIColor(white:0.8,alpha:0.35+CGFloat(i%6)*0.1))
            n.run(.repeatForever(.sequence([.fadeAlpha(to:0.3,duration:Double(i%5+1)),.fadeAlpha(to:1,duration:Double(i%4+1))])))
            sky.addChild(n)
        }
        let moon=dot(CGPoint(x:323,y:369),24,UIColor(red:0.26,green:0.30,blue:0.48,alpha:1));sky.addChild(moon)
        for i in 0..<12{
            let p=CGPoint(x:CGFloat((i*17)%30)-15,y:CGFloat((i*23)%32)-16)
            moon.addChild(dot(p,CGFloat(2+i%4),UIColor(red:0.18,green:0.22,blue:0.38,alpha:0.5)))
        }
    }
    private func makeCannon(){
        cannon.removeAllChildren();cannon.position=CGPoint(x:195,y:89);cannon.zPosition=10
        let base=SKShapeNode(rectOf:CGSize(width:36,height:13),cornerRadius:4);base.fillColor=UIColor(red:0.18,green:0.29,blue:0.37,alpha:1);base.strokeColor=UIColor(red:0.47,green:0.80,blue:0.87,alpha:1);base.lineWidth=1.5;base.position.y = -10;cannon.addChild(base)
        let barrel=SKShapeNode(rectOf:CGSize(width:12,height:34),cornerRadius:3);barrel.name="barrel";barrel.position.y=13;barrel.fillColor=UIColor(red:0.26,green:0.43,blue:0.56,alpha:1);barrel.strokeColor=UIColor(red:0.60,green:0.92,blue:1,alpha:1);barrel.lineWidth=1.6;cannon.addChild(barrel)
        cannon.addChild(dot(.zero,9,UIColor(red:0.37,green:0.71,blue:0.82,alpha:1)))
    }
    private func drawLandscape(){
        guard let g=game else{return}
        landscape.removeAllChildren()
        let p=g.terraformProgress/100
        let color=UIColor(hue:CGFloat(g.world.hue*(1-p)+0.34*p),saturation:0.63,brightness:0.42,alpha:1)
        let renderer=UIGraphicsImageRenderer(size:CGSize(width:390,height:128))
        let img=renderer.image{ ctx in
            let cg=ctx.cgContext
            let path=CGMutablePath();path.move(to:CGPoint(x:0,y:128))
            for x in stride(from:0,through:390,by:2){
                let xx=CGFloat(x)
                let yy=44+CGFloat(pow(Double(xx-195)/195,2))*43+sin(xx*0.054)*3
                path.addLine(to:CGPoint(x:xx,y:yy))
            }
            path.addLine(to:CGPoint(x:390,y:128));path.closeSubpath()
            cg.saveGState();cg.addPath(path);cg.clip()
            color.setFill();cg.fill(CGRect(x:0,y:0,width:390,height:128))
            for i in 0..<3200{
                let x=CGFloat((i*127+31)%390),y=CGFloat((i*79+19)%128)
                let b=CGFloat(0.25+Double(i%7)*0.065)
                UIColor(hue:CGFloat(g.world.hue*(1-p)+0.32*p),saturation:0.53,brightness:b,alpha:0.36).setFill()
                cg.fill(CGRect(x:x,y:y,width:CGFloat(2+i%9),height:CGFloat(2+i%4)))
            }
            if g.s.terraform[1]>15{
                UIColor(red:0.08,green:0.38,blue:0.57,alpha:0.65).setFill()
                for i in 0..<Int(g.s.terraform[1]/5){cg.fillEllipse(in:CGRect(x:CGFloat((i*47)%390),y:CGFloat(78+i%3*12),width:38,height:9))}
            }
            cg.restoreGState()
        }
        let ground=SKSpriteNode(texture:SKTexture(image:img),size:CGSize(width:390,height:128));ground.texture?.filteringMode = .nearest;ground.position=CGPoint(x:195,y:64);landscape.addChild(ground)
        if g.s.terraform[0]>0{
            let atmosphere=SKShapeNode(ellipseOf:CGSize(width:470,height:170));atmosphere.position=CGPoint(x:195,y:-5);atmosphere.strokeColor=UIColor(red:0.18,green:0.65,blue:1,alpha:CGFloat(g.s.terraform[0]/100)*0.6);atmosphere.lineWidth=7;atmosphere.glowWidth=4;atmosphere.fillColor = .clear;atmosphere.zPosition = -1;landscape.addChild(atmosphere)
        }
        for i in 0..<Int(g.s.terraform[2]*0.55){
            let x=CGFloat((i*71+17)%390)
            if abs(x-195)<28{continue}
            let y=84-CGFloat(pow(Double(x-195)/195,2))*43
            let tree=SKNode();tree.position=CGPoint(x:x,y:y)
            let trunk=SKSpriteNode(color:UIColor(red:0.29,green:0.18,blue:0.10,alpha:1),size:CGSize(width:2,height:8));trunk.position.y=3;tree.addChild(trunk)
            for j in 0..<3{let n=SKSpriteNode(color:UIColor(hue:0.29+CGFloat(j)*0.025,saturation:0.68,brightness:0.51+CGFloat(j)*0.13,alpha:1),size:CGSize(width:CGFloat(12-j*3),height:4));n.position.y=CGFloat(7+j*3);tree.addChild(n)}
            landscape.addChild(tree)
        }
        for i in 0..<Int(g.s.terraform[3]/10){
            let bird=SKLabelNode(text:"⌁");bird.fontSize=13;bird.fontColor=UIColor(red:0.7,green:0.92,blue:0.95,alpha:1);bird.position=CGPoint(x:CGFloat(i*43%390),y:CGFloat(115+i%3*12));landscape.addChild(bird)
            bird.run(.repeatForever(.sequence([.moveBy(x:36,y:6,duration:2),.moveBy(x:-36,y:-6,duration:2)])))
        }
    }
    private func asteroid(){
        guard let g=game else{return}
        let rare=Int.random(in:0..<20)==0
        let boss=Int.random(in:0..<32)==0 && g.s.kills>15
        let radius:CGFloat=boss ? 29:rare ? 16:CGFloat.random(in:10...21)
        let rock=SKNode();rock.position=CGPoint(x:CGFloat.random(in:25...365),y:470);rock.zPosition=2
        let path=CGMutablePath()
        for i in 0..<11{
            let a=CGFloat(i)*2*CGFloat.pi/11
            let r=radius*CGFloat.random(in:0.78...1.13)
            let p=CGPoint(x:cos(a)*r,y:sin(a)*r)
            if i==0{path.move(to:p)}else{path.addLine(to:p)}
        }
        path.closeSubpath()
        let body=SKShapeNode(path:path)
        let hue:CGFloat=rare ? 0.80:boss ? 0.025:CGFloat.random(in:0.05...0.13)
        body.fillColor=UIColor(hue:hue,saturation:0.49,brightness:0.48,alpha:1);body.strokeColor=UIColor(hue:hue,saturation:0.42,brightness:0.82,alpha:1);body.lineWidth=1.5;rock.addChild(body)
        for _ in 0..<5{
            let a=CGFloat.random(in:0...6.28),d=CGFloat.random(in:0...radius*0.6)
            let crater=dot(CGPoint(x:cos(a)*d,y:sin(a)*d),radius*CGFloat.random(in:0.12...0.23),UIColor(hue:hue,saturation:0.45,brightness:0.28,alpha:0.7));rock.addChild(crater)
        }
        if rare{let gem=SKShapeNode(rectOf:CGSize(width:9,height:9));gem.zRotation=0.78;gem.fillColor=UIColor(red:0.75,green:0.42,blue:1,alpha:1);gem.strokeColor = .white;gem.glowWidth=3;rock.addChild(gem)}
        if boss{let ring=SKShapeNode(circleOfRadius:radius+5);ring.strokeColor = .systemOrange;ring.glowWidth=2;ring.fillColor = .clear;rock.addChild(ring)}
        let hp=(rare ? 25:boss ? 230:Double(radius)*1.25)*g.difficulty
        let bar=SKSpriteNode(color:rare ? .systemPurple:.systemTeal,size:CGSize(width:radius*2,height:2));bar.name="hp";bar.position.y=radius+8;rock.addChild(bar)
        addChild(rock)
        rocks.append(Rock(node:rock,hp:hp,maxHP:hp,dx:CGFloat.random(in:-31...31),dy:-CGFloat.random(in:22...49)*CGFloat(g.world.gravity),radius:radius,value:Double(radius)*(boss ? 9:rare ? 3:1)*pow(2.1,Double(g.s.world))*pow(1.7,Double(g.s.sector)),rare:rare,boss:boss))
    }
    private func line(_ a:CGPoint,_ b:CGPoint,_ color:UIColor,_ width:CGFloat=3){
        let p=CGMutablePath();p.move(to:a);p.addLine(to:b)
        let n=SKShapeNode(path:p);n.strokeColor=color;n.lineWidth=width;n.glowWidth=2;n.zPosition=8;addChild(n);n.run(.sequence([.fadeOut(withDuration:0.18),.removeFromParent()]))
    }
    private func burst(_ p:CGPoint,_ color:UIColor,_ count:Int){
        for i in 0..<count{
            let a=CGFloat.random(in:0...6.28),r=CGFloat.random(in:10...65)
            let n=SKSpriteNode(color:color,size:CGSize(width:CGFloat(i%3+2),height:CGFloat(i%3+2)));n.position=p;n.zPosition=6;addChild(n)
            n.run(.sequence([.group([.moveBy(x:cos(a)*r,y:sin(a)*r,duration:0.42),.fadeOut(withDuration:0.42),.rotate(byAngle:2,duration:0.42)]),.removeFromParent()]))
        }
        let ring=SKShapeNode(circleOfRadius:9);ring.position=p;ring.strokeColor=color;ring.lineWidth=1.5;ring.zPosition=6;addChild(ring);ring.run(.sequence([.group([.scale(to:4,duration:0.28),.fadeOut(withDuration:0.28)]),.removeFromParent()]))
    }
    private func fireWeapon(){
        guard let g=game,!rocks.isEmpty else{return}
        let kind=g.s.weapon,w=weapons[kind]
        let origin=cannon.position
        let target=held ? aim:rocks.min(by:{ $0.node.position.y < $1.node.position.y })!.node.position
        let a=atan2(target.y-origin.y,target.x-origin.x)
        cannon.childNode(withName:"barrel")?.zRotation=a-CGFloat.pi/2
        let color=UIColor(hue:CGFloat(w.hue),saturation:0.65,brightness:1,alpha:1)
        if kind==2 || kind==5 || kind==9{
            let eligible=rocks.indices.sorted{distance(rocks[$0].node.position,target)<distance(rocks[$1].node.position,target)}
            let count=kind==9 ? 3:1
            for i in eligible.prefix(count){line(origin,rocks[i].node.position,color,kind==9 ? 5:2);impact(i,g.damage,kind)}
        }else{
            let count=(kind==3 ? 5:1)+(g.s.equipped.contains(1) ? 2:0)
            for i in 0..<count{
                let ang=a+(CGFloat(i)-CGFloat(count-1)/2)*0.13
                let speed=CGFloat(w.speed)
                let n=SKShapeNode(circleOfRadius:kind>=8 ? 5:kind==1 || kind==4 ? 3.5:2.6);n.fillColor=color;n.strokeColor = .white;n.lineWidth=0.7;n.glowWidth=2;n.position=CGPoint(x:origin.x+cos(ang)*22,y:origin.y+sin(ang)*22);n.zPosition=7;addChild(n)
                shots.append(Shot(node:n,dx:cos(ang)*speed,dy:sin(ang)*speed,kind:kind,damage:g.damage,life:2,pierce:0))
            }
        }
        burst(CGPoint(x:origin.x+cos(a)*22,y:origin.y+sin(a)*22),color,3)
    }
    private func distance(_ a:CGPoint,_ b:CGPoint)->CGFloat{hypot(a.x-b.x,a.y-b.y)}
    private func impact(_ index:Int,_ damage:Double,_ kind:Int){
        guard let g=game,rocks.indices.contains(index),rocks[index].hp>0 else{return}
        hits+=1
        let p=rocks[index].node.position
        let mod=g.s.equipped
        let alloy=g.s.alloy
        let d=damage*(mod.contains(2) && hits%4==0 ? 3:1)
        rocks[index].hp-=d
        let color=UIColor(hue:CGFloat(weapons[kind].hue),saturation:0.65,brightness:1,alpha:1)
        burst(p,color,3)
        if [1,8,10,11].contains(kind) || [1,8,10,11].contains(alloy) || mod.contains(6){
            let range:CGFloat=mod.contains(6) ? 85:50
            for i in rocks.indices where i != index && distance(rocks[i].node.position,p)<range{rocks[i].hp-=d*0.5}
        }
        if kind==5 || alloy==5 || mod.contains(0){
            let near=rocks.indices.filter{$0 != index && distance(rocks[$0].node.position,p)<115}.sorted{distance(rocks[$0].node.position,p)<distance(rocks[$1].node.position,p)}
            var from=p
            for i in near.prefix(3){line(from,rocks[i].node.position,.systemCyan,2);rocks[i].hp-=d*0.65;from=rocks[i].node.position}
        }
        if kind==6 || kind==11 || alloy==6 || alloy==11 || mod.contains(3){
            for i in rocks.indices where i != index{
                let q=rocks[i].node.position,dist=max(1,distance(q,p))
                if dist<150{rocks[i].dx+=(p.x-q.x)/dist*65;rocks[i].dy+=(p.y-q.y)/dist*45}
            }
        }
        if kind==7 || alloy==7 || mod.contains(4){rocks[index].slow=0.35}
        if alloy==3{rocks[index].hp-=d*0.4}
    }
    override func update(_ time:TimeInterval){
        guard let g=game else{return}
        let dt=min(0.045,max(0,last==0 ? 0:time-last));last=time
        if worldID != g.s.world+g.s.sector*8{
            worldID=g.s.world+g.s.sector*8
            rocks.forEach{$0.node.removeFromParent()};shots.forEach{$0.node.removeFromParent()};rocks=[];shots=[];growth = -1
        }
        let gr=Int(g.terraformProgress*4)
        if gr != growth{growth=gr;drawLandscape()}
        spawn+=dt;fire+=dt
        let interval=max(0.30,0.87-Double(g.wave-1)*0.015)
        if spawn>interval && rocks.count<30{spawn=0;asteroid()}
        if fire>=g.fireDelay && (held || g.s.autoFire){fire=0;fireWeapon()}
        for i in rocks.indices{
            rocks[i].node.position.x+=rocks[i].dx*CGFloat(dt*rocks[i].slow)
            rocks[i].node.position.y+=rocks[i].dy*CGFloat(dt*rocks[i].slow)
            if rocks[i].node.position.x<12 || rocks[i].node.position.x>378{rocks[i].dx = -rocks[i].dx}
            rocks[i].node.zRotation+=CGFloat(dt*0.12)
            rocks[i].slow=min(1,rocks[i].slow+dt*0.15)
            rocks[i].node.childNode(withName:"hp")?.xScale=CGFloat(max(0,rocks[i].hp/rocks[i].maxHP))
        }
        for i in shots.indices.reversed(){
            var s=shots[i]
            if (s.kind==4 || g.s.alloy==4) && !rocks.isEmpty{
                let p=s.node.position
                if let target=rocks.min(by:{distance($0.node.position,p)<distance($1.node.position,p)}){
                    let a=atan2(target.node.position.y-p.y,target.node.position.x-p.x),speed=hypot(s.dx,s.dy)
                    s.dx=s.dx*0.88+cos(a)*speed*0.12;s.dy=s.dy*0.88+sin(a)*speed*0.12
                }
            }
            s.node.position.x+=s.dx*CGFloat(dt);s.node.position.y+=s.dy*CGFloat(dt);s.life-=dt
            var remove=s.life<=0 || s.node.position.y>480 || s.node.position.x < -30 || s.node.position.x>420
            if !remove,let r=rocks.indices.first(where:{rocks[$0].hp>0 && distance(rocks[$0].node.position,s.node.position)<rocks[$0].radius+5}){
                impact(r,s.damage,s.kind);remove=true
            }
            if remove{s.node.removeFromParent();shots.remove(at:i)}else{shots[i]=s}
        }
        for i in rocks.indices.reversed(){
            if rocks[i].hp<=0{
                let r=rocks[i];let p=r.node.position
                let value=r.value*(g.s.equipped.contains(5) ? 1.35:1)
                g.destroyed(value:value,rare:r.rare)
                burst(p,r.rare ? .systemPurple:.systemOrange,r.boss ? 26:12)
                if g.s.equipped.contains(8){for j in rocks.indices where j != i && distance(rocks[j].node.position,p)<75{rocks[j].hp-=g.damage*0.8}}
                let label=SKLabelNode(fontNamed:"Menlo-Bold");label.text="+"+number(value*g.rewardMult);label.fontSize=11;label.fontColor=r.rare ? .systemPurple:.systemMint;label.position=p;label.zPosition=12;addChild(label);label.run(.sequence([.group([.moveBy(x:0,y:24,duration:0.7),.fadeOut(withDuration:0.7)]),.removeFromParent()]))
                r.node.removeFromParent();rocks.remove(at:i)
            }else if rocks[i].node.position.y<65{
                rocks[i].node.removeFromParent();rocks.remove(at:i)
            }
        }
    }
    override func touchesBegan(_ touches:Set<UITouch>,with event:UIEvent?){if let t=touches.first{held=true;aim=t.location(in:self);fire=10}}
    override func touchesMoved(_ touches:Set<UITouch>,with event:UIEvent?){if let t=touches.first{aim=t.location(in:self)}}
    override func touchesEnded(_ touches:Set<UITouch>,with event:UIEvent?){held=false}
    override func touchesCancelled(_ touches:Set<UITouch>,with event:UIEvent?){held=false}
}
