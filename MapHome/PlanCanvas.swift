import SwiftUI

struct PlanLayers: Equatable {
    var furniture = true
    var fixtures = true
    var measures = true
    var names = true
}

/// Desenha um andar da planta. É usado na tela, no PDF e na imagem.
struct PlanCanvas: View {
    let plan: FloorPlan
    let layers: PlanLayers
    var zoom: CGFloat = 1
    var pan: CGSize = .zero

    var body: some View {
        Canvas { context, size in
            guard let map = PlanMapping(points: plan.allPoints, size: size, zoom: zoom, pan: pan) else { return }

            for room in plan.rooms {
                for outline in room.outlines {
                    context.fill(map.polygon(outline), with: .color(Color(white: 0.96)))
                }
            }

            for item in plan.items where item.isFixture ? layers.fixtures : layers.furniture {
                draw(item, in: context, map: map)
            }

            for wall in plan.walls {
                context.stroke(map.line(wall), with: .color(.black),
                               style: StrokeStyle(lineWidth: 5, lineCap: .square))
            }
            for opening in plan.openings {
                eraseWall(opening, in: context, map: map)
                context.stroke(map.line(opening), with: .color(.gray),
                               style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
            }
            for door in plan.doors {
                eraseWall(door, in: context, map: map)
                context.stroke(map.line(door), with: .color(.brown), lineWidth: 2.5)
            }
            for window in plan.windows {
                eraseWall(window, in: context, map: map)
                context.stroke(map.line(window), with: .color(.blue), lineWidth: 5)
                context.stroke(map.line(window), with: .color(.white), lineWidth: 2)
            }

            if layers.measures {
                for wall in plan.walls where wall.length >= 0.4 {
                    drawMeasure(of: wall, in: context, map: map)
                }
            }
            if layers.names {
                for room in plan.rooms { drawLabel(of: room, in: context, map: map) }
            }
        }
        .background(Color.white)
        .environment(\.colorScheme, .light)
    }

    private func eraseWall(_ segment: PlanSegment, in context: GraphicsContext, map: PlanMapping) {
        context.stroke(map.line(segment), with: .color(.white), lineWidth: 7)
    }

    private func draw(_ item: PlanItem, in context: GraphicsContext, map: PlanMapping) {
        let path = map.polygon(item.corners)
        let color: Color = item.isFixture ? .teal : .orange
        context.fill(path, with: .color(color.opacity(0.18)))
        context.stroke(path, with: .color(color), lineWidth: 1)

        let bounds = path.boundingRect
        guard bounds.width > 34, bounds.height > 12 else { return }
        context.draw(
            Text(item.name).font(.system(size: 8)).foregroundColor(.black),
            at: CGPoint(x: bounds.midX, y: bounds.midY)
        )
    }

    private func drawMeasure(of wall: PlanSegment, in context: GraphicsContext, map: PlanMapping) {
        let a = map.point(wall.a)
        let b = map.point(wall.b)
        guard hypot(b.x - a.x, b.y - a.y) > 30 else { return }

        // Mantém o texto sempre legível, nunca de cabeça para baixo.
        var angle = atan2(b.y - a.y, b.x - a.x)
        if angle > .pi / 2 { angle -= .pi }
        if angle <= -.pi / 2 { angle += .pi }

        var local = context
        local.translateBy(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
        local.rotate(by: .radians(Double(angle)))
        local.draw(
            Text(Format.meters(wall.length)).font(.system(size: 9)).foregroundColor(.black),
            at: CGPoint(x: 0, y: -10)
        )
    }

    private func drawLabel(of room: PlanRoom, in context: GraphicsContext, map: PlanMapping) {
        var label = Text(room.name).font(.system(size: 12, weight: .bold))
        if let area = room.area {
            label = label + Text("\n" + Format.area(area)).font(.system(size: 10))
        }
        context.draw(label.foregroundColor(.black), at: map.point(room.center))
    }
}

/// Converte metros em pontos de tela, com a planta centralizada.
private struct PlanMapping {
    private let scale: CGFloat
    private let middle: PlanPoint
    private let origin: CGPoint

    init?(points: [PlanPoint], size: CGSize, zoom: CGFloat, pan: CGSize) {
        let xs = points.map { $0.x }
        let ys = points.map { $0.y }
        guard let minX = xs.min(), let maxX = xs.max(),
              let minY = ys.min(), let maxY = ys.max(),
              size.width > 80, size.height > 80 else { return nil }

        let margin: CGFloat = 28
        let width = CGFloat(max(maxX - minX, 0.5))
        let height = CGFloat(max(maxY - minY, 0.5))
        scale = min((size.width - 2 * margin) / width, (size.height - 2 * margin) / height) * zoom
        middle = PlanPoint(x: (minX + maxX) / 2, y: (minY + maxY) / 2)
        origin = CGPoint(x: size.width / 2 + pan.width, y: size.height / 2 + pan.height)
    }

    func point(_ p: PlanPoint) -> CGPoint {
        CGPoint(
            x: origin.x + CGFloat(p.x - middle.x) * scale,
            y: origin.y + CGFloat(p.y - middle.y) * scale
        )
    }

    func line(_ segment: PlanSegment) -> Path {
        var path = Path()
        path.move(to: point(segment.a))
        path.addLine(to: point(segment.b))
        return path
    }

    func polygon(_ points: [PlanPoint]) -> Path {
        var path = Path()
        path.addLines(points.map { point($0) })
        path.closeSubpath()
        return path
    }
}

/// Planta com zoom e arraste.
struct InteractivePlan: View {
    let plan: FloorPlan
    let layers: PlanLayers

    @State private var zoom: CGFloat = 1
    @State private var pan: CGSize = .zero
    @GestureState private var pinch: CGFloat = 1
    @GestureState private var drag: CGSize = .zero

    var body: some View {
        PlanCanvas(
            plan: plan,
            layers: layers,
            zoom: zoom * pinch,
            pan: CGSize(width: pan.width * pinch + drag.width, height: pan.height * pinch + drag.height)
        )
        .contentShape(Rectangle())
        .gesture(
            DragGesture()
                .updating($drag) { value, state, _ in state = value.translation }
                .onEnded { value in
                    pan.width += value.translation.width
                    pan.height += value.translation.height
                }
        )
        .simultaneousGesture(
            MagnifyGesture()
                .updating($pinch) { value, state, _ in state = value.magnification }
                .onEnded { value in
                    let updated = min(max(zoom * value.magnification, 0.5), 8)
                    pan.width *= updated / zoom
                    pan.height *= updated / zoom
                    zoom = updated
                }
        )
        .onTapGesture(count: 2) {
            zoom = 1
            pan = .zero
        }
    }
}
