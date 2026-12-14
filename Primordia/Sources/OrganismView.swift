import SwiftUI

struct OrganismView: View {
    let stage: Int
    let hue: Double
    let levels: [String:Int]
    let boost: Double
    let tap: () -> Void
    @State private var pulses: [Pulse] = []
    private struct Pulse: Identifiable {
        let id = UUID()
        let position: CGPoint
        let date = Date()
    }
    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0/30)) { frame in
            Canvas { ctx, size in
                render(ctx, size: size, date: frame.date)
            }
        }
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance:0).onEnded { v in
            tap()
            pulses = pulses.filter{ Date().timeIntervalSince($0.date)<0.7 }
            pulses.append(Pulse(position:v.location))
        })
        .clipShape(RoundedRectangle(cornerRadius:24))
        .overlay(alignment:.bottom) {
            Text("КОСНИСЬ ДЛЯ ПОГЛОЩЕНИЯ").font(.system(size:10,weight:.semibold,design:.monospaced)).tracking(1.7)
                .foregroundStyle(.white.opacity(0.45)).padding(.bottom,12).allowsHitTesting(false)
        }
    }
    private func render(_ ctx: GraphicsContext, size: CGSize, date: Date) {
                let t = date.timeIntervalSinceReferenceDate
                let w = Double(size.width)
                let h = Double(size.height)
                let center = CGPoint(x:w/2, y:h/2)
                let color = Color(hue:hue,saturation:0.72,brightness:0.96)
                let radius: Double = min(w,h) * (0.23 + Double(stage)*0.008)
                var g = ctx
                let bg = Path(CGRect(origin:.zero,size:size))
                g.fill(bg, with:.radialGradient(Gradient(colors:[color.opacity(0.13),Color(red:0.025,green:0.06,blue:0.10)]),center:center,startRadius:0,endRadius:max(w,h)*0.7))
                for i in 0..<85 {
                    let k = Double(i)
                    let x = (sin(k*127.1)*0.5+0.5)*w + sin(t*0.22+k)*9
                    let y = (cos(k*91.7)*0.5+0.5)*h + cos(t*0.31+k)*8
                    let r = 0.6 + Double(i%4)*0.55
                    let p = Path(ellipseIn:CGRect(x:x,y:y,width:r*2,height:r*2))
                    g.fill(p,with:.color(color.opacity(0.12+0.22*(sin(t+k)*0.5+0.5))))
                }
                let orbit = Path(ellipseIn:CGRect(x:center.x-radius*1.54,y:center.y-radius*1.54,width:radius*3.08,height:radius*3.08))
                g.stroke(orbit,with:.color(color.opacity(0.13)),style:StrokeStyle(lineWidth:1,dash:[2,8]))
                for i in 0..<8 {
                    let a = Double(i)*Double.pi/4+t*0.06
                    let p = CGPoint(x:center.x+cos(a)*radius*1.54,y:center.y+sin(a)*radius*1.54)
                    g.fill(Path(ellipseIn:CGRect(x:p.x-2,y:p.y-2,width:4,height:4)),with:.color(color.opacity(0.6)))
                }
                if stage >= 4 {
                    let count = 5+stage*2
                    for j in 0..<count {
                        let a = Double(j)*2*Double.pi/Double(count)
                        var path = Path()
                        path.move(to:center)
                        for i in 1...25 {
                            let f = Double(i)/25
                            let ang = a + sin(f*5+t*0.8+Double(j))*0.16*f
                            let length = radius*(0.6+f*(0.8+0.16*sin(Double(j)*8)))
                            path.addLine(to:CGPoint(x:center.x+cos(ang)*length,y:center.y+sin(ang)*length))
                        }
                        g.stroke(path,with:.color(color.opacity(0.14)),style:StrokeStyle(lineWidth:8,lineCap:.round))
                        g.stroke(path,with:.color(color.opacity(0.65)),style:StrokeStyle(lineWidth:2,lineCap:.round))
                    }
                }
                let lobes = stage < 3 ? 1 : min(12,stage*2-3)
                for i in 0..<lobes {
                    let a = Double(i)*2*Double.pi/Double(lobes) + t*0.075
                    let offset = lobes == 1 ? 0 : radius*0.68
                    let pos = CGPoint(x:center.x+cos(a)*offset,y:center.y+sin(a)*offset)
                    let r = lobes == 1 ? radius : radius*0.52
                    cell(&g,at:pos,r:r,t:t+Double(i)*0.8,color:color,detail:stage)
                }
                if lobes > 1 { cell(&g,at:center,r:radius*0.65,t:t,color:color,detail:stage+2) }
                if stage == 8 {
                    for i in 0..<3 {
                        let r = radius*(1.15+Double(i)*0.17)
                        g.stroke(Path(ellipseIn:CGRect(x:center.x-r,y:center.y-r,width:2*r,height:2*r)),with:.color(color.opacity(0.24)),style:StrokeStyle(lineWidth:1.5,dash:[5,9]))
                    }
                }
                if levels["cilia",default:0]>0 && stage<4 {
                    for i in 0..<26 {
                        let a=Double(i)*2*Double.pi/26
                        var p=Path()
                        p.move(to:CGPoint(x:center.x+cos(a)*radius*0.97,y:center.y+sin(a)*radius*0.97))
                        p.addQuadCurve(to:CGPoint(x:center.x+cos(a+0.09*sin(t*4+a))*radius*1.25,y:center.y+sin(a+0.09*sin(t*4+a))*radius*1.25),control:CGPoint(x:center.x+cos(a+0.14)*radius*1.13,y:center.y+sin(a+0.14)*radius*1.13))
                        g.stroke(p,with:.color(color.opacity(0.55)),lineWidth:1.3)
                    }
                }
                for pulse in pulses {
                    let age=date.timeIntervalSince(pulse.date)
                    if age >= 0 && age < 0.65 {
                        let r=8+age*90
                        g.stroke(Path(ellipseIn:CGRect(x:pulse.position.x-r,y:pulse.position.y-r,width:2*r,height:2*r)),with:.color(color.opacity(1-age/0.65)),lineWidth:2)
                    }
                }
                if boost>1 { g.stroke(Path(roundedRect:CGRect(x:2,y:2,width:w-4,height:h-4),cornerRadius:24),with:.color(.yellow.opacity(0.6)),lineWidth:2) }
    }
    private func cell(_ g: inout GraphicsContext, at p:CGPoint,r:Double,t:Double,color:Color,detail:Int) {
        var outline = Path()
        for i in 0...80 {
            let a=Double(i)*2*Double.pi/80
            let rr=r*(1+0.045*sin(a*5+t*1.3)+0.025*cos(a*9-t*1.5))
            let q=CGPoint(x:p.x+cos(a)*rr,y:p.y+sin(a)*rr)
            if i==0 { outline.move(to:q) } else { outline.addLine(to:q) }
        }
        outline.closeSubpath()
        g.drawLayer { glow in
            glow.addFilter(.blur(radius:12))
            glow.stroke(outline,with:.color(color.opacity(0.65)),lineWidth:7)
        }
        g.fill(outline,with:.radialGradient(Gradient(colors:[color.opacity(0.28),color.opacity(0.07),color.opacity(0.32)]),center:p,startRadius:0,endRadius:r))
        g.stroke(outline,with:.color(color.opacity(0.85)),lineWidth:2.2)
        let inner = Path(ellipseIn:CGRect(x:p.x-r*0.33,y:p.y-r*0.33,width:r*0.66,height:r*0.66))
        g.fill(inner,with:.radialGradient(Gradient(colors:[.white.opacity(0.65),color.opacity(0.7),color.opacity(0.08)]),center:p,startRadius:0,endRadius:r*0.33))
        g.stroke(inner,with:.color(color.opacity(0.55)),lineWidth:1)
        for j in 0..<(7+min(detail,8)*2) {
            let a=Double(j)*2.399+t*0.12
            let d=r*(0.42+Double(j%4)*0.09)
            let x=p.x+cos(a)*d,y=p.y+sin(a)*d
            let s=r*(0.025+Double(j%3)*0.012)
            g.fill(Path(ellipseIn:CGRect(x:x-s,y:y-s,width:s*2,height:s*2)),with:.color(color.opacity(0.65)))
            if detail>=2 {
                var line=Path()
                line.move(to:CGPoint(x:x,y:y))
                line.addQuadCurve(to:CGPoint(x:p.x+cos(a+0.7)*d,y:p.y+sin(a+0.7)*d),control:CGPoint(x:p.x+cos(a+0.35)*d*1.12,y:p.y+sin(a+0.35)*d*1.12))
                g.stroke(line,with:.color(color.opacity(0.36)),lineWidth:1)
            }
        }
    }
}
