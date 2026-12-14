import SwiftUI
import SceneKit
import UIKit

struct PlanetView:UIViewRepresentable {
    let stage:Int
    let tap:()->Void
    func makeCoordinator()->Coordinator {Coordinator(tap:tap)}
    func makeUIView(context:Context)->SCNView {
        let v=SCNView()
        v.scene=SCNScene()
        v.backgroundColor=UIColor(red:0.018,green:0.025,blue:0.065,alpha:1)
        v.antialiasingMode = .multisampling4X
        v.allowsCameraControl=true
        v.autoenablesDefaultLighting=false
        v.isPlaying=true
        v.preferredFramesPerSecond=60
        let camera=SCNNode();camera.camera=SCNCamera();camera.position=SCNVector3(0,0.65,7.8)
        camera.camera?.fieldOfView=44
        v.scene!.rootNode.addChildNode(camera);v.pointOfView=camera
        let ambient=SCNNode();ambient.light=SCNLight();ambient.light?.type = .ambient;ambient.light?.intensity=230;ambient.light?.color=UIColor(red:0.45,green:0.55,blue:0.9,alpha:1)
        v.scene!.rootNode.addChildNode(ambient)
        let sun=SCNNode();sun.light=SCNLight();sun.light?.type = .directional;sun.light?.intensity=1350;sun.light?.color=UIColor(red:1,green:0.9,blue:0.75,alpha:1);sun.eulerAngles=SCNVector3(-0.65,-0.75,0)
        v.scene!.rootNode.addChildNode(sun)
        let rim=SCNNode();rim.light=SCNLight();rim.light?.type = .omni;rim.light?.intensity=480;rim.light?.color=UIColor(red:0.2,green:0.4,blue:1,alpha:1);rim.position=SCNVector3(-3,-1,-3)
        v.scene!.rootNode.addChildNode(rim)
        let stars=SCNNode()
        for i in 0..<260 {
            let a=Double(i)*2.399963, z=1-2*(Double(i)+0.5)/260
            let rad=sqrt(max(0,1-z*z))*18
            let dot=SCNSphere(radius:CGFloat(0.012+Double(i%5)*0.004))
            let m=SCNMaterial();m.lightingModel = .constant;m.diffuse.contents=UIColor(white:0.35+CGFloat(i%7)*0.09,alpha:1)
            dot.materials=[m]
            let n=SCNNode(geometry:dot);n.position=SCNVector3(Float(cos(a)*rad),Float(z*18),Float(sin(a)*rad));stars.addChildNode(n)
        }
        v.scene!.rootNode.addChildNode(stars)
        let gesture=UITapGestureRecognizer(target:context.coordinator,action:#selector(Coordinator.tapped))
        v.addGestureRecognizer(gesture)
        return v
    }
    func updateUIView(_ v:SCNView,context:Context) {
        context.coordinator.tap=tap
        guard context.coordinator.stage != stage else{return}
        context.coordinator.stage=stage
        v.scene?.rootNode.childNode(withName:"planet",recursively:false)?.removeFromParentNode()
        let root=makePlanet(stage)
        root.name="planet";v.scene?.rootNode.addChildNode(root)
        root.runAction(.repeatForever(.rotateBy(x:0,y:CGFloat.pi*2,z:0,duration:48)))
    }
    class Coordinator:NSObject {
        var stage = -1
        var tap:()->Void
        init(tap:@escaping ()->Void){self.tap=tap}
        @objc func tapped(){tap()}
    }
    private func texture(_ stage:Int)->UIImage {
        let size=CGSize(width:1024,height:512)
        let renderer=UIGraphicsImageRenderer(size:size)
        return renderer.image { context in
            let cg=context.cgContext
            let baseHue:CGFloat=[0.61,0.09,0.07,0.55,0.10,0.035,0.13,0.62,0.75,0.58,0.68,0.8][stage]
            UIColor(hue:baseHue,saturation:0.62,brightness:0.36,alpha:1).setFill();cg.fill(CGRect(origin:.zero,size:size))
            if stage==4 || stage==5 || stage==6 {
                for i in 0..<160 {
                    let y=CGFloat(i)*3.2
                    let hue=baseHue+0.035*sin(CGFloat(i)*0.35)
                    let b=0.4+0.32*(sin(CGFloat(i)*0.19)*0.5+0.5)
                    UIColor(hue:hue,saturation:0.68,brightness:b,alpha:0.8).setFill()
                    let path=UIBezierPath();path.move(to:CGPoint(x:0,y:y))
                    for x in stride(from:0,through:1024,by:16) {
                        let yy=y+sin(CGFloat(x)*0.012+CGFloat(i)*0.17)*8
                        path.addLine(to:CGPoint(x:CGFloat(x),y:yy))
                    }
                    path.addLine(to:CGPoint(x:1024,y:y+8));path.addLine(to:CGPoint(x:0,y:y+8));path.close();path.fill()
                }
            } else {
                for i in 0..<4200 {
                    let k=Double(i)
                    let x=(sin(k*127.1)*0.5+0.5)*1024
                    let y=(cos(k*91.7)*0.5+0.5)*512
                    let wave=sin(x*0.015+sin(y*0.018)*3)+cos(y*0.02+x*0.005)
                    let land=stage==3 && wave>0.15
                    let hue=land ? 0.26+CGFloat(i%7)*0.012 : baseHue+CGFloat(i%9)*0.006
                    let brightness=CGFloat(0.25+0.35*(sin(k*13.7)*0.5+0.5))
                    UIColor(hue:hue,saturation:land ? 0.63:0.52,brightness:brightness,alpha:0.38).setFill()
                    let r=CGFloat(5+i%28)
                    cg.fillEllipse(in:CGRect(x:CGFloat(x),y:CGFloat(y),width:r*2,height:r))
                }
            }
        }
    }
    private func makePlanet(_ stage:Int)->SCNNode {
        let root=SCNNode()
        if stage==0 {
            for i in 0..<160 {
                let k=Double(i),a=k*2.39996,r=0.15+1.5*sqrt(Double(i%43)/43)
                let g=SCNSphere(radius:CGFloat(0.018+Double(i%7)*0.009))
                let m=SCNMaterial();m.diffuse.contents=UIColor(hue:CGFloat(0.52+Double(i%6)*0.035),saturation:0.6,brightness:0.95,alpha:1);m.emission.contents=m.diffuse.contents;g.materials=[m]
                let n=SCNNode(geometry:g);n.position=SCNVector3(Float(cos(a)*r),Float(sin(k*15)*0.6),Float(sin(a)*r));root.addChildNode(n)
            }
            return root
        }
        let radius:CGFloat=stage==1 ? 0.85:stage==2 ? 1.04:1.28
        let sphere=SCNSphere(radius:radius);sphere.segmentCount=96
        let mat=SCNMaterial()
        mat.diffuse.contents=texture(stage);mat.roughness.contents=0.85
        mat.lightingModel = .physicallyBased
        if stage==5 || stage==6 || stage==7 || stage==11 {
            mat.emission.contents=texture(stage);mat.emission.intensity=0.6
        }
        if stage==8 {mat.diffuse.contents=UIColor.black;mat.lightingModel = .constant}
        sphere.materials=[mat]
        root.addChildNode(SCNNode(geometry:sphere))
        if stage==3 || stage==4 || stage==6 || stage==7 {
            let shell=SCNSphere(radius:radius*1.025);shell.segmentCount=64
            let glow=SCNMaterial();glow.diffuse.contents=UIColor(red:0.2,green:0.5,blue:1,alpha:0.06);glow.emission.contents=UIColor(red:0.05,green:0.15,blue:0.35,alpha:1);glow.transparency=0.12;glow.blendMode = .add;glow.writesToDepthBuffer=false
            shell.materials=[glow];root.addChildNode(SCNNode(geometry:shell))
        }
        if stage>=2 {
            let rings=stage==8 ? 12:stage>=9 ? 5:stage==4 ? 8:2
            let ringRoot=SCNNode();ringRoot.eulerAngles=SCNVector3(0.35,0,0.25)
            for i in 0..<rings {
                let torus=SCNTorus(ringRadius:radius+0.22+CGFloat(i)*0.09,pipeRadius:stage==8 ? 0.045:0.013)
                torus.ringSegmentCount=120;torus.pipeSegmentCount=8
                let m=SCNMaterial();m.lightingModel = .constant
                m.diffuse.contents=UIColor(hue:stage==8 ? CGFloat(0.04+Double(i)*0.007):0.58,saturation:0.72,brightness:0.95,alpha:stage==8 ? 0.95:0.38)
                torus.materials=[m];ringRoot.addChildNode(SCNNode(geometry:torus))
            }
            root.addChildNode(ringRoot)
        }
        if stage>=9 {
            for i in 0..<(stage==9 ? 6:stage==10 ? 48:80) {
                let a=Double(i)*2.39996,r=1.5+Double(i%12)*0.09
                let g=SCNSphere(radius:CGFloat(0.035+Double(i%5)*0.018))
                let m=SCNMaterial();m.lightingModel = .constant;m.diffuse.contents=UIColor(hue:CGFloat(i%10)/10,saturation:0.45,brightness:1,alpha:1);g.materials=[m]
                let n=SCNNode(geometry:g);n.position=SCNVector3(Float(cos(a)*r),Float(sin(Double(i))*0.22),Float(sin(a)*r));root.addChildNode(n)
            }
        }
        return root
    }
}
