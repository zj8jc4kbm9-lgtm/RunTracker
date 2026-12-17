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
        .sheet(isPresented: $show) {
            VStack {
                Text("Медаль за дистанцию").font(.headline)
                MedalScene(meters: meters, reduced: reduced).accessibilityHidden(true)
                Text(RunAward.title(meters)).font(.largeTitle.bold())
                Text(date.formatted(date: .long, time: .omitted)).foregroundStyle(.secondary)
                Button("Готово") { show = false }.buttonStyle(.bordered).padding()
            }.padding().presentationDetents([.medium, .large])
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
        for sign: Float in [-1, 1] {
            add(SCNTorus(ringRadius: 0.88, pipeRadius: 0.028), color, sign * 0.08).eulerAngles.x = .pi / 2
            let text = SCNText(string: meters == 21098 ? "21.1" : (meters == 42195 ? "42.2" : "\(meters / 1000)"), extrusionDepth: 0.6)
            text.font = .systemFont(ofSize: 10, weight: .black)
            text.flatness = 0.1
            let label = add(text, .darkGray, sign * 0.081)
            let (lo, hi) = label.boundingBox
            label.pivot = SCNMatrix4MakeTranslation((lo.x + hi.x)/2, (lo.y + hi.y)/2, 0)
            let scale = min(0.1, 1.42 / max(1, hi.x - lo.x))
            label.scale = SCNVector3(scale, scale, scale)
            if sign < 0 { label.eulerAngles.y = .pi }
        }
        if !reduced {
            let turn = SCNAction.rotateBy(x: 0, y: 2 * .pi, z: 0, duration: 1.3)
            turn.timingMode = .easeInEaseOut
            coin.runAction(turn)
        }
        context.coordinator.coin = coin
        view.addGestureRecognizer(UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.rotate(_:))))
        return view
    }
    func updateUIView(_ uiView: SCNView, context: Context) {
        uiView.pointOfView?.camera?.orthographicScale = 1.25 * Double(max(1, uiView.bounds.height / max(1, uiView.bounds.width)))
    }
    func makeCoordinator() -> Coordinator { Coordinator() }
    final class Coordinator: NSObject {
        weak var coin: SCNNode?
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
        }
    }
}
