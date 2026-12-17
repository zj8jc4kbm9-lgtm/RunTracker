import SwiftUI
import SceneKit

struct MedalCollection: View {
    let runs: [RunRecord]
    var body: some View {
        DisclosureGroup {
            ForEach(RunAward.distances, id: \.self) { meters in
                if let first = RunAward.first(meters, in: runs) {
                    MedalButton(meters: meters, date: first.startedAt)
                } else {
                    Label(RunAward.title(meters), systemImage: "lock")
                        .foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading).padding(10)
                }
            }
        } label: {
            Label("Медали за дистанцию", systemImage: "medal").font(.headline)
        }.padding(16).background(.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 22))
    }
}

struct MedalButton: View {
    let meters: Int
    let date: Date
    @State private var show = false
    @Environment(\.accessibilityReduceMotion) private var reduced
    var body: some View {
        Button { show = true } label: {
            HStack {
                Image(systemName: "medal.fill").foregroundStyle(Color.runAccent)
                    .padding(10).background(Color.runPanel, in: Circle())
                VStack(alignment: .leading) {
                    Text(RunAward.title(meters)).font(.headline)
                    Text(date.formatted(date: .long, time: .omitted)).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.caption)
            }.padding(.vertical, 6)
        }.buttonStyle(.plain)
        .fullScreenCover(isPresented: $show) {
            ZStack {
                RadialGradient(colors: [Color(white: 0.21), Color(white: 0.05)],
                               center: .center, startRadius: 0, endRadius: 420).ignoresSafeArea()
                VStack(spacing: 12) {
                    HStack {
                        Text("Медаль за дистанцию").font(.headline)
                        Spacer()
                        Button { show = false } label: {
                            Image(systemName: "xmark").frame(width: 44, height: 44).runGlassCircle()
                        }.accessibilityLabel("Закрыть")
                    }
                    Spacer(minLength: 0)
                    MedalScene(meters: meters, reduced: reduced)
                        .aspectRatio(1, contentMode: .fit)
                        .accessibilityHidden(true)
                    Text(RunAward.title(meters)).font(.largeTitle.bold())
                    Text(date.formatted(date: .long, time: .omitted)).foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                    Label("Проведи пальцем, чтобы вращать", systemImage: "hand.draw")
                        .font(.footnote).foregroundStyle(.secondary)
                }.padding(20)
            }.preferredColorScheme(.dark)
        }
    }
}

private struct MedalScene: UIViewRepresentable {
    let meters: Int
    let reduced: Bool
    func makeUIView(context: Context) -> SCNView {
        let view = SCNView()
        view.backgroundColor = .clear
        view.antialiasingMode = .multisampling4X
        let scene = SCNScene()
        view.scene = scene
        let camera = SCNNode()
        camera.camera = SCNCamera()
        camera.camera?.usesOrthographicProjection = true
        camera.camera?.projectionDirection = .vertical
        camera.camera?.orthographicScale = 1.25
        camera.position.z = 5
        scene.rootNode.addChildNode(camera)
        view.pointOfView = camera
        let light = SCNNode()
        light.light = SCNLight()
        light.light?.type = .omni
        light.position = SCNVector3(-2, 3, 4)
        scene.rootNode.addChildNode(light)
        let fill = SCNNode()
        fill.light = SCNLight()
        fill.light?.type = .ambient
        fill.light?.intensity = 420
        scene.rootNode.addChildNode(fill)
        let coin = SCNNode()
        scene.rootNode.addChildNode(coin)
        let color: UIColor = meters < 5000 ? .systemOrange : (meters < 10000 ? .lightGray : .systemYellow)
        func add(_ shape: SCNGeometry, _ tint: UIColor, _ z: Float) -> SCNNode {
            let material = SCNMaterial()
            material.diffuse.contents = tint
            material.lightingModel = .blinn
            material.specular.contents = UIColor.white
            shape.materials = [material]
            let node = SCNNode(geometry: shape)
            node.position.z = z
            coin.addChildNode(node)
            return node
        }
        let disk = SCNCylinder(radius: 1, height: 0.16)
        disk.radialSegmentCount = 96
        add(disk, color, 0).eulerAngles.x = .pi / 2
        // A raised, fluted edge catches the light as the medal turns.
        let rib = SCNBox(width: 0.026, height: 0.016, length: 0.135, chamferRadius: 0.004)
        for i in 0..<96 {
            let angle = Float(i) * .pi / 48
            let node = add(rib, color, 0)
            node.position = SCNVector3(0.998 * cos(angle), 0.998 * sin(angle), 0)
            node.eulerAngles.z = angle
        }
        for sign: Float in [-1, 1] {
            add(SCNTorus(ringRadius: 0.91, pipeRadius: 0.032), color, sign * 0.08).eulerAngles.x = .pi / 2
            add(SCNTorus(ringRadius: 0.82, pipeRadius: 0.009), color, sign * 0.08).eulerAngles.x = .pi / 2
        }
        func embossed(_ value: String, width: Float, y: Float, scaleLimit: Float) {
            let text = SCNText(string: value, extrusionDepth: 0.45)
            text.font = .systemFont(ofSize: 10, weight: .black)
            text.flatness = 0.1
            text.chamferRadius = 0.08
            let label = add(text, UIColor(white: 0.13, alpha: 1), 0.081)
            let (lo, hi) = label.boundingBox
            label.pivot = SCNMatrix4MakeTranslation((lo.x + hi.x)/2, (lo.y + hi.y)/2, 0)
            let scale = min(scaleLimit, width / max(1, hi.x - lo.x))
            label.scale = SCNVector3(scale, scale, scale)
            label.position.y = y
        }
        let number = meters == 21098 ? "21.1" : (meters == 42195 ? "42.2" : "\(meters / 1000)")
        embossed(number, width: 1.34, y: 0.12, scaleLimit: 0.102)
        embossed("К М", width: 0.5, y: -0.43, scaleLimit: 0.024)
        // The reverse uses the same artwork as the app icon.
        add(SCNCylinder(radius: 0.8, height: 0.014), .black, -0.085).eulerAngles.x = .pi / 2
        let mark = SCNPlane(width: 2.35, height: 2.35)
        let face = add(mark, .black, -0.094)
        face.eulerAngles.y = .pi
        mark.firstMaterial?.lightingModel = .constant
        mark.firstMaterial?.diffuse.contents = UIImage(named: "RunTrackerMark")
        mark.firstMaterial?.specular.contents = UIColor.black
        mark.firstMaterial?.blendMode = .add
        mark.firstMaterial?.writesToDepthBuffer = false
        face.renderingOrder = 10
        if !reduced {
            let turn = SCNAction.rotateBy(x: 0, y: 2 * .pi, z: 0, duration: 1.3)
            turn.timingMode = .easeInEaseOut
            coin.runAction(turn)
        }
        context.coordinator.reduced = reduced
        context.coordinator.coin = coin
        view.addGestureRecognizer(UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.rotate(_:))))
        return view
    }
    func updateUIView(_ uiView: SCNView, context: Context) {
        context.coordinator.reduced = reduced
    }
    func makeCoordinator() -> Coordinator { Coordinator() }
    final class Coordinator: NSObject {
        weak var coin: SCNNode?
        var reduced = false
        @objc func rotate(_ pan: UIPanGestureRecognizer) {
            guard let coin else { return }
            if pan.state == .began {
                let current = coin.presentation.eulerAngles
                coin.removeAllActions()
                coin.eulerAngles = current
            }
            let delta = pan.translation(in: pan.view)
            coin.eulerAngles.y += Float(delta.x / 85)
            coin.eulerAngles.x += Float(delta.y / 85)
            pan.setTranslation(.zero, in: pan.view)
            if pan.state == .ended && !reduced {
                let v = pan.velocity(in: pan.view)
                let speed = hypot(v.x, v.y)
                guard speed > 120 else { return }
                let duration = min(1.15, 0.18 + speed / 2600)
                let angle = min(2.5 * CGFloat.pi, speed * duration / 170)
                let spin = SCNAction.rotateBy(x: v.y / speed * angle, y: v.x / speed * angle,
                                              z: 0, duration: Double(duration))
                spin.timingMode = .easeOut
                coin.runAction(spin)
            }
        }
    }
}
