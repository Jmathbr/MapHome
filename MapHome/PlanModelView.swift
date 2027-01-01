import SceneKit
import SwiftUI
import UIKit

/// Tudo de que o 3D precisa. Quando muda, a cena é refeita.
struct ModelContent: Equatable {
    var plan: FloorPlan
    /// Planta atual, para achar as portas das paredes que saem.
    var currentPlan: FloorPlan?
    var layers: PlanLayers
    var showsEveryItem = false
    var changes: WallChanges?
    var palette: PlanPalette
}

/// Planta em 3D: um dedo gira, dois dedos aproximam.
struct PlanModelView: UIViewRepresentable {
    let content: ModelContent
    /// Muda quando o usuário toca em Centralizar.
    let centerRequest: Int
    let onRoom: ((UUID) -> Void)?

    func makeUIView(context: Context) -> ModelStage { ModelStage() }

    func updateUIView(_ view: ModelStage, context: Context) {
        view.onRoom = onRoom
        view.show(content, centerRequest: centerRequest)
    }
}

final class ModelStage: UIView, UIGestureRecognizerDelegate {
    var onRoom: ((UUID) -> Void)?

    private let sceneView = SCNView()
    private let cameraNode = SCNNode()
    private let camera = SCNCamera()
    private var content: ModelContent?
    private var centerRequest = 0
    private var labels: [(room: PlanRoom, view: UILabel)] = []

    private var target = SCNVector3(0, 0.8, 0)
    private var yaw = 0.4
    private var pitch = 1.05
    private var distance = 10.0
    private let halfAngle = 0.42

    init() {
        super.init(frame: .zero)
        camera.projectionDirection = .horizontal
        camera.fieldOfView = CGFloat(halfAngle * 2 * 180 / Double.pi)
        camera.zNear = 0.1
        camera.zFar = 200
        cameraNode.camera = camera

        sceneView.antialiasingMode = .multisampling4X
        sceneView.isUserInteractionEnabled = false
        addSubview(sceneView)

        let pan = UIPanGestureRecognizer(target: self, action: #selector(turn))
        pan.maximumNumberOfTouches = 1
        let pinch = UIPinchGestureRecognizer(target: self, action: #selector(approach))
        let tap = UITapGestureRecognizer(target: self, action: #selector(touch))
        for gesture in [pan, pinch, tap] as [UIGestureRecognizer] {
            gesture.delegate = self
            addGestureRecognizer(gesture)
        }
        isAccessibilityElement = false
    }

    required init?(coder: NSCoder) { nil }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
    ) -> Bool { true }

    override func layoutSubviews() {
        super.layoutSubviews()
        sceneView.frame = bounds
        updateCamera()
    }

    func show(_ updated: ModelContent, centerRequest request: Int) {
        let isFirst = content == nil
        if content != updated {
            content = updated
            rebuild(updated)
        }
        if isFirst || request != centerRequest {
            centerRequest = request
            resetCamera()
        }
        updateCamera()
    }

    private func resetCamera() {
        guard let plan = content?.plan, let box = PlanBounds(plan.structurePoints) else { return }
        target = SCNVector3(Float(box.center.x), 0.8, Float(box.center.y))
        yaw = 0.4
        pitch = 1.05
        distance = max(box.width / 0.62, box.depth / 0.72, 5) * 1.32 + 1.4
    }

    // MARK: - Gestos

    @objc private func turn(_ gesture: UIPanGestureRecognizer) {
        let move = gesture.translation(in: self)
        gesture.setTranslation(.zero, in: self)
        yaw -= Double(move.x) * 0.01
        pitch = min(max(pitch + Double(move.y) * 0.01, 0.15), 1.5)
        updateCamera()
    }

    @objc private func approach(_ gesture: UIPinchGestureRecognizer) {
        distance = min(max(distance / Double(gesture.scale), 3), 60)
        gesture.scale = 1
        updateCamera()
    }

    @objc private func touch(_ gesture: UITapGestureRecognizer) {
        let point = gesture.location(in: self)
        for label in labels.reversed() where !label.view.isHidden {
            if label.view.frame.insetBy(dx: -6, dy: -8).contains(point) {
                onRoom?(label.room.id)
                return
            }
        }
    }

    // MARK: - Câmera

    private func updateCamera() {
        let position = SCNVector3(
            target.x + Float(distance * sin(yaw) * cos(pitch)),
            target.y + Float(distance * sin(pitch)),
            target.z + Float(distance * cos(yaw) * cos(pitch))
        )
        cameraNode.position = position
        cameraNode.look(at: target, up: SCNVector3(0, 1, 0), localFront: SCNVector3(0, 0, -1))
        placeLabels()
    }

    /// Projeta os nomes dos cômodos na tela.
    private func placeLabels() {
        guard bounds.width > 0, bounds.height > 0 else { return }
        // Vetores da câmera: direita, cima e frente.
        let right = (x: cos(yaw), y: 0.0, z: -sin(yaw))
        let up = (x: -sin(yaw) * sin(pitch), y: cos(pitch), z: -cos(yaw) * sin(pitch))
        let back = (x: sin(yaw) * cos(pitch), y: sin(pitch), z: cos(yaw) * cos(pitch))
        let scale = Double(bounds.width) / 2 / tan(halfAngle)

        for label in labels {
            let x = label.room.center.x - Double(target.x)
            let y = 0.1 - Double(target.y)
            let z = label.room.center.y - Double(target.z)
            let across = x * right.x + y * right.y + z * right.z
            let above = x * up.x + y * up.y + z * up.z
            let depth = distance - (x * back.x + y * back.y + z * back.z)
            label.view.isHidden = depth < 0.2
            guard depth >= 0.2 else { continue }
            label.view.center = CGPoint(
                x: bounds.midX + CGFloat(across / depth * scale),
                y: bounds.midY - CGFloat(above / depth * scale)
            )
        }
    }

    // MARK: - Cena

    private func rebuild(_ content: ModelContent) {
        let scene = SCNScene()
        let background = UIColor(Color(hex: content.palette.background3D))
        scene.background.contents = background
        backgroundColor = background
        scene.rootNode.addChildNode(cameraNode)
        addLights(to: scene)

        let plan = content.plan
        for (index, room) in plan.rooms.enumerated() {
            for outline in room.outlines { scene.rootNode.addChildNode(floor(outline, index: index)) }
        }
        if let changes = content.changes {
            for wall in changes.kept { add(wall, color: 0x9ea8ad, plan: plan, to: scene) }
            for wall in changes.new { add(wall, color: 0x29ad66, plan: plan, to: scene) }
            for wall in changes.gone { add(wall, color: 0xed3338, plan: content.currentPlan ?? plan, to: scene) }
        } else {
            for wall in plan.walls { add(wall, color: 0xf5f5f7, plan: plan, to: scene) }
        }
        for item in plan.items {
            let isVisible = item.isFixture ? content.layers.fixtures : content.layers.furniture
            if isVisible || content.showsEveryItem { add(item, to: scene) }
        }
        sceneView.scene = scene
        sceneView.pointOfView = cameraNode
        rebuildLabels(content)
    }

    private func addLights(to scene: SCNScene) {
        let ambient = SCNLight()
        ambient.type = .ambient
        ambient.intensity = 620
        let ambientNode = SCNNode()
        ambientNode.light = ambient
        scene.rootNode.addChildNode(ambientNode)

        let sun = SCNLight()
        sun.type = .directional
        sun.intensity = 520
        let sunNode = SCNNode()
        sunNode.light = sun
        sunNode.eulerAngles = SCNVector3(-1.05, 0.6, 0)
        scene.rootNode.addChildNode(sunNode)
    }

    private func material(_ hex: UInt32, opacity: CGFloat = 1) -> SCNMaterial {
        let material = SCNMaterial()
        material.lightingModel = .lambert
        material.diffuse.contents = UIColor(Color(hex: hex))
        material.transparency = opacity
        material.isDoubleSided = true
        return material
    }

    private func floor(_ outline: [PlanPoint], index: Int) -> SCNNode {
        let path = UIBezierPath()
        for (position, point) in outline.enumerated() {
            let corner = CGPoint(x: point.x, y: point.y)
            if position == 0 { path.move(to: corner) } else { path.addLine(to: corner) }
        }
        path.close()
        let shape = SCNShape(path: path, extrusionDepth: 0.04)
        shape.materials = [material(index % 2 == 0 ? 0xdee0db : 0xccd1cc)]
        let node = SCNNode(geometry: shape)
        // O desenho nasce em pé; deitamos no chão.
        node.eulerAngles = SCNVector3(Float.pi / 2, 0, 0)
        node.position = SCNVector3(0, -0.03, 0)
        return node
    }

    private func add(_ wall: PlanSegment, color: UInt32, plan: FloorPlan, to scene: SCNScene) {
        let length = wall.length
        guard length > 0.01 else { return }
        let height = Geometry.height(of: wall, rooms: plan.rooms)
        let angle = atan2(wall.b.y - wall.a.y, wall.b.x - wall.a.x)
        for piece in Geometry.pieces(of: wall, height: height, in: plan) {
            var start = piece.start
            var end = piece.end
            let thickness: Double
            let look: SCNMaterial
            switch piece.kind {
            case .wall:
                thickness = 0.1
                look = material(color)
                // Fecha os cantos entre paredes vizinhas.
                if start < 0.001 { start -= 0.05 }
                if end > length - 0.001 { end += 0.05 }
            case .glass:
                thickness = 0.03
                look = material(0x8cc2f2, opacity: 0.75)
            case .door:
                thickness = 0.04
                look = material(0xa87345)
            }
            let box = SCNBox(
                width: CGFloat(end - start), height: CGFloat(piece.top - piece.bottom),
                length: CGFloat(thickness), chamferRadius: 0
            )
            box.materials = [look]
            let node = SCNNode(geometry: box)
            let along = (start + end) / 2
            node.position = SCNVector3(
                Float(wall.a.x + cos(angle) * along),
                Float((piece.top + piece.bottom) / 2),
                Float(wall.a.y + sin(angle) * along)
            )
            node.eulerAngles = SCNVector3(0, Float(-angle), 0)
            scene.rootNode.addChildNode(node)
        }
    }

    private func add(_ item: PlanItem, to scene: SCNScene) {
        let height = max(item.height, 0.02)
        let geometry: SCNGeometry
        if item.isRound {
            geometry = SCNCylinder(radius: CGFloat(item.width / 2), height: CGFloat(height))
        } else {
            geometry = SCNBox(
                width: CGFloat(max(item.width, 0.02)), height: CGFloat(height),
                length: CGFloat(max(item.depth, 0.02)), chamferRadius: 0.02
            )
        }
        geometry.materials = [material(item.isFixture ? 0x5cadab : 0xcc8f61)]
        let node = SCNNode(geometry: geometry)
        let center = item.center
        node.position = SCNVector3(Float(center.x), Float((item.bottom ?? 0) + height / 2), Float(center.y))
        node.eulerAngles = SCNVector3(0, Float(-item.angle), 0)
        scene.rootNode.addChildNode(node)
    }

    private func rebuildLabels(_ content: ModelContent) {
        labels.forEach { $0.view.removeFromSuperview() }
        labels = []
        guard content.layers.names else { return }
        for room in content.plan.rooms {
            let label = PaddedLabel()
            label.numberOfLines = 2
            label.textAlignment = .center
            label.attributedText = caption(room, content: content)
            label.backgroundColor = UIColor(content.palette.wall).withAlphaComponent(0.88)
            label.layer.cornerRadius = 8
            label.layer.masksToBounds = true
            label.sizeToFit()
            addSubview(label)
            labels.append((room: room, view: label))
        }
    }

    private func caption(_ room: PlanRoom, content: ModelContent) -> NSAttributedString {
        let color = UIColor(content.palette.floor)
        let result = NSMutableAttributedString(string: room.name, attributes: [
            .font: UIFont.systemFont(ofSize: 12, weight: .semibold), .foregroundColor: color,
        ])
        guard content.layers.measures, let width = room.width, let depth = room.depth else { return result }
        var attributes: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 11), .foregroundColor: color,
        ]
        result.append(NSAttributedString(string: "\n", attributes: attributes))
        if room.correctedWidth != nil || room.correctedDepth != nil {
            attributes[.underlineStyle] = NSUnderlineStyle.single.rawValue
            attributes[.underlineColor] = UIColor(content.palette.mark)
        }
        let size = "\(Format.number(width)) × \(Format.number(depth))"
        result.append(NSAttributedString(string: size, attributes: attributes))
        return result
    }
}

private final class PaddedLabel: UILabel {
    private let padding = UIEdgeInsets(top: 3, left: 8, bottom: 4, right: 8)

    override func drawText(in rect: CGRect) {
        super.drawText(in: rect.inset(by: padding))
    }

    override func sizeThatFits(_ size: CGSize) -> CGSize {
        let inner = super.sizeThatFits(CGSize(width: 220, height: 80))
        return CGSize(width: inner.width + padding.left + padding.right, height: inner.height + padding.top + padding.bottom)
    }
}
