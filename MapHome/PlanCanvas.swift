import SwiftUI

/// Converte metros em pontos de tela, com a planta centralizada.
struct PlanMapping {
    let scale: CGFloat
    private let middle: PlanPoint
    private let origin: CGPoint

    init?(
        bounds: PlanBounds?, size: CGSize, insets: EdgeInsets,
        zoom: CGFloat = 1, pan: CGSize = .zero
    ) {
        let free = CGSize(
            width: size.width - insets.leading - insets.trailing,
            height: size.height - insets.top - insets.bottom
        )
        guard let bounds, free.width > 20, free.height > 20 else { return nil }
        scale = min(free.width / CGFloat(max(bounds.width, 0.5)), free.height / CGFloat(max(bounds.depth, 0.5))) * zoom
        middle = bounds.center
        origin = CGPoint(
            x: insets.leading + free.width / 2 + pan.width,
            y: insets.top + free.height / 2 + pan.height
        )
    }

    func point(_ p: PlanPoint) -> CGPoint {
        CGPoint(
            x: origin.x + CGFloat(p.x - middle.x) * scale,
            y: origin.y + CGFloat(p.y - middle.y) * scale
        )
    }

    func plan(_ p: CGPoint) -> PlanPoint {
        PlanPoint(
            x: middle.x + Double((p.x - origin.x) / scale),
            y: middle.y + Double((p.y - origin.y) / scale)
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

/// Desenha um andar da planta. É usado na tela, no PDF e na imagem.
struct PlanCanvas: View {
    let plan: FloorPlan
    let layers: PlanLayers
    var palette: PlanPalette = .print
    var insets = EdgeInsets(top: 28, leading: 28, bottom: 28, trailing: 28)
    var zoom: CGFloat = 1
    var pan: CGSize = .zero
    /// Limites fixos, para a planta não pular enquanto um móvel é arrastado.
    var bounds: PlanBounds?
    var photoCounts: [UUID: Int] = [:]
    var isPlanning = false
    var changes: WallChanges?
    var selection: UUID?
    var selectionHasClash = false

    private static let furniture = Color(hex: 0xb9794a)
    private static let fixture = Color(hex: 0x2f8583)
    private static let glass = Color(hex: 0x3a86c8)

    var body: some View {
        Canvas { context, size in
            guard let map = PlanMapping(
                bounds: bounds ?? PlanBounds(plan.allPoints), size: size, insets: insets, zoom: zoom, pan: pan
            ) else { return }

            drawGrid(in: context, size: size, map: map)
            for room in plan.rooms {
                for outline in room.outlines {
                    context.fill(map.polygon(outline), with: .color(palette.floor.opacity(0.85)))
                }
            }
            if isPlanning {
                for room in plan.rooms {
                    context.draw(text(room.name, 12, .semibold, palette.muted), at: map.point(room.center))
                }
            }
            for item in plan.items where isPlanning || (item.isFixture ? layers.fixtures : layers.furniture) {
                draw(item, in: context, map: map)
            }
            drawWalls(in: context, map: map)
            drawHoles(in: context, map: map)
            if let changes { drawChanges(changes, in: context, map: map) }
            if layers.measures {
                for wall in changes?.kept ?? plan.walls { drawMeasure(of: wall, in: context, map: map) }
            }
            if !isPlanning {
                for room in plan.rooms { drawLabel(of: room, in: context, map: map) }
            }
            drawSelection(in: context, map: map)
        }
        .background(palette.background)
    }

    // MARK: - Estrutura

    private func drawGrid(in context: GraphicsContext, size: CGSize, map: PlanMapping) {
        let start = map.plan(.zero)
        let end = map.plan(CGPoint(x: size.width, y: size.height))
        guard end.x - start.x < 200, end.y - start.y < 200 else { return }
        var path = Path()
        var x = start.x.rounded(.up)
        while x < end.x {
            let position = map.point(PlanPoint(x: x, y: 0)).x
            path.move(to: CGPoint(x: position, y: 0))
            path.addLine(to: CGPoint(x: position, y: size.height))
            x += 1
        }
        var y = start.y.rounded(.up)
        while y < end.y {
            let position = map.point(PlanPoint(x: 0, y: y)).y
            path.move(to: CGPoint(x: 0, y: position))
            path.addLine(to: CGPoint(x: size.width, y: position))
            y += 1
        }
        context.stroke(path, with: .color(palette.grid), lineWidth: 1)
    }

    private func drawWalls(in context: GraphicsContext, map: PlanMapping) {
        if let changes {
            let style = StrokeStyle(lineWidth: 5, lineCap: .square)
            for wall in changes.kept {
                context.stroke(map.line(wall), with: .color(palette.muted.opacity(0.6)), style: style)
            }
            for wall in changes.new {
                context.stroke(map.line(wall), with: .color(Theme.new), lineWidth: 8)
            }
        } else {
            let style = StrokeStyle(lineWidth: 6, lineCap: .square)
            for wall in plan.walls {
                context.stroke(map.line(wall), with: .color(palette.wall), style: style)
            }
        }
    }

    private func drawHoles(in context: GraphicsContext, map: PlanMapping) {
        for opening in plan.openings {
            context.stroke(map.line(opening), with: .color(palette.floor), lineWidth: 8)
            context.stroke(map.line(opening), with: .color(palette.muted),
                           style: StrokeStyle(lineWidth: 1.2, dash: [4, 3]))
        }
        for door in plan.doors {
            context.stroke(map.line(door), with: .color(palette.floor), lineWidth: 8)
            context.stroke(map.line(door), with: .color(Self.furniture), lineWidth: 3)
        }
        for window in plan.windows {
            context.stroke(map.line(window), with: .color(palette.floor), lineWidth: 8)
            context.stroke(map.line(window), with: .color(Self.glass), lineWidth: 6)
            context.stroke(map.line(window), with: .color(.white), lineWidth: 2.5)
        }
    }

    private func drawChanges(_ changes: WallChanges, in context: GraphicsContext, map: PlanMapping) {
        for wall in changes.gone {
            context.stroke(map.line(wall), with: .color(Theme.gone), lineWidth: 8)
        }
        for wall in changes.gone { drawTag("sai", on: wall, color: Theme.gone, in: context, map: map) }
        for wall in changes.new { drawTag("entra", on: wall, color: Theme.new, in: context, map: map) }
    }

    private func drawTag(
        _ word: String, on wall: PlanSegment, color: Color, in context: GraphicsContext, map: PlanMapping
    ) {
        let isLong = CGFloat(wall.length) * map.scale > 80
        let label = isLong ? "\(word) \(Format.number(wall.measure))" : word
        drawChip(text(label, 12, .bold, .white), color: color, offset: -17, along: wall, in: context, map: map)
    }

    // MARK: - Textos

    private func text(_ value: String, _ size: CGFloat, _ weight: Font.Weight, _ color: Color) -> Text {
        Text(value).font(.system(size: size, weight: weight)).foregroundColor(color)
    }

    /// Texto sobre a parede, sempre legível, nunca de cabeça para baixo.
    private func drawChip(
        _ label: Text, color: Color, offset: CGFloat, underline: Color? = nil,
        along wall: PlanSegment, in context: GraphicsContext, map: PlanMapping
    ) {
        let a = map.point(wall.a)
        let b = map.point(wall.b)
        var angle = atan2(b.y - a.y, b.x - a.x)
        if angle > .pi / 2 - 0.01 { angle -= .pi }
        if angle <= -.pi / 2 - 0.01 { angle += .pi }

        var local = context
        local.translateBy(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
        local.rotate(by: .radians(Double(angle)))
        let resolved = local.resolve(label)
        let size = resolved.measure(in: CGSize(width: 400, height: 60))
        let box = CGRect(
            x: -size.width / 2 - 4, y: offset - size.height / 2 - 1,
            width: size.width + 8, height: size.height + 2
        )
        local.fill(Path(roundedRect: box, cornerRadius: 4), with: .color(color))
        local.draw(resolved, at: CGPoint(x: 0, y: offset))
        if let underline {
            let line = CGRect(x: -size.width / 2, y: offset + size.height / 2 - 1, width: size.width, height: 1.4)
            local.fill(Path(line), with: .color(underline))
        }
    }

    private func drawMeasure(of wall: PlanSegment, in context: GraphicsContext, map: PlanMapping) {
        guard CGFloat(wall.length) * map.scale > 38 else { return }
        let label = Text(Format.number(wall.measure)).font(Theme.number(11)).foregroundColor(palette.wall)
        drawChip(
            label, color: palette.floor.opacity(0.87), offset: -13,
            underline: wall.correctedLength == nil ? nil : palette.mark,
            along: wall, in: context, map: map
        )
    }

    private func drawLabel(of room: PlanRoom, in context: GraphicsContext, map: PlanMapping) {
        let photos = layers.media ? photoCounts[room.id] ?? 0 : 0
        guard layers.names || photos > 0 else { return }
        var details: [String] = []
        if layers.names, let area = room.measuredArea { details.append(Format.area(area)) }

        var label = Text("")
        if layers.names { label = text(room.name, 12, .semibold, palette.wall) }
        if !details.isEmpty || photos > 0 {
            if layers.names { label = label + Text("\n") }
            label = label + text(details.joined(), 11, .regular, palette.muted)
            if photos > 0 {
                label = label + text(details.isEmpty ? "" : "  ", 11, .regular, palette.muted)
                    + Text(Image(systemName: "camera")).font(.system(size: 9)).foregroundColor(palette.muted)
                    + text(" \(photos)", 11, .regular, palette.muted)
            }
        }
        let resolved = context.resolve(label)
        let size = resolved.measure(in: CGSize(width: 220, height: 80))
        let center = map.point(room.center)
        let box = CGRect(
            x: center.x - size.width / 2 - 5, y: center.y - size.height / 2 - 2,
            width: size.width + 10, height: size.height + 4
        )
        context.fill(Path(roundedRect: box, cornerRadius: 6), with: .color(palette.floor.opacity(0.85)))
        context.draw(resolved, in: box.insetBy(dx: 5, dy: 2))
    }

    // MARK: - Móveis

    private func draw(_ item: PlanItem, in context: GraphicsContext, map: PlanMapping) {
        let path = map.polygon(item.outline)
        let color = item.isFixture ? Self.fixture : Self.furniture
        if isPlanning { context.fill(path, with: .color(palette.floor)) }
        context.fill(path, with: .color(color.opacity(isPlanning ? 0.3 : 0.15)))
        context.stroke(path, with: .color(color), lineWidth: 1.2)

        guard isPlanning else { return }
        let resolved = context.resolve(text(item.name, 11, .semibold, palette.wall))
        let size = resolved.measure(in: CGSize(width: 300, height: 40))
        let box = path.boundingRect
        guard box.width > size.width + 6, box.height > 14 else { return }
        context.draw(resolved, at: CGPoint(x: box.midX, y: box.midY))
    }

    private func drawSelection(in context: GraphicsContext, map: PlanMapping) {
        guard let selection else { return }
        if let wall = plan.walls.first(where: { $0.id == selection }) {
            context.stroke(map.line(wall), with: .color(Theme.tape), lineWidth: 7)
            return
        }
        guard let item = plan.items.first(where: { $0.id == selection }) else { return }
        let color = selectionHasClash ? palette.error : Theme.tape
        let path = map.polygon(item.outline)
        context.fill(path, with: .color(color.opacity(0.25)))
        context.stroke(path, with: .color(color), lineWidth: 3)

        let box = path.boundingRect
        let width = (item.isRound ? "Ø " : "") + Format.number(item.width)
        drawDimension(width, at: CGPoint(x: box.midX, y: box.minY - 24), in: context)
        if !item.isRound {
            drawDimension(Format.number(item.depth), at: CGPoint(x: box.minX - 30, y: box.midY), in: context)
        }
        for handle in SelectionHandles.points(of: item, map: map) {
            let circle = Path(ellipseIn: CGRect(x: handle.x - 7, y: handle.y - 7, width: 14, height: 14))
            context.fill(circle, with: .color(Theme.tape))
            context.stroke(circle, with: .color(palette.wall), lineWidth: 2)
        }
    }

    private func drawDimension(_ value: String, at point: CGPoint, in context: GraphicsContext) {
        let resolved = context.resolve(
            Text(value).font(Theme.number(13)).foregroundColor(palette.background)
        )
        let size = resolved.measure(in: CGSize(width: 200, height: 40))
        let box = CGRect(
            x: point.x - size.width / 2 - 6, y: point.y - size.height / 2 - 2,
            width: size.width + 12, height: size.height + 4
        )
        context.fill(Path(roundedRect: box, cornerRadius: 6), with: .color(palette.wall))
        context.draw(resolved, at: point)
    }
}

/// Bolinhas nos cantos do móvel selecionado, um pouco para fora.
enum SelectionHandles {
    static func points(of item: PlanItem, map: PlanMapping) -> [CGPoint] {
        let center = map.point(item.center)
        return item.corners.map { corner in
            let point = map.point(corner)
            let dx = point.x - center.x
            let dy = point.y - center.y
            let length = max(hypot(dx, dy), 1)
            return CGPoint(x: point.x + dx / length * 12, y: point.y + dy / length * 12)
        }
    }
}

/// Miniatura da planta nos cartões.
struct PlanThumbnail: View {
    let plan: FloorPlan
    var isHero = false
    @Environment(\.colorScheme) private var scheme

    private var visible: FloorPlan {
        plan.filtered(story: plan.stories.first ?? 0)
    }

    var body: some View {
        Canvas { context, size in
            let plan = visible
            let margin: CGFloat = isHero ? 26 : 12
            let insets = EdgeInsets(top: isHero ? 42 : margin, leading: margin, bottom: margin, trailing: margin)
            guard let map = PlanMapping(bounds: PlanBounds(plan.structurePoints), size: size, insets: insets) else {
                return
            }
            let palette = PlanPalette.screen(scheme)
            let floor = isHero ? Color(hex: 0x24454e) : palette.floor
            let wall = isHero ? Color.white : palette.wall
            let width: CGFloat = isHero ? 4 : 2.5

            for room in plan.rooms {
                for outline in room.outlines { context.fill(map.polygon(outline), with: .color(floor)) }
            }
            if isHero {
                for item in plan.items {
                    context.fill(map.polygon(item.outline), with: .color(Theme.tape.opacity(0.25)))
                }
            }
            for segment in plan.walls {
                context.stroke(map.line(segment), with: .color(wall),
                               style: StrokeStyle(lineWidth: width, lineCap: .square))
            }
            for segment in plan.doors + plan.openings {
                context.stroke(map.line(segment), with: .color(floor), lineWidth: width + 1)
            }
            for segment in plan.windows {
                context.stroke(map.line(segment), with: .color(Color(hex: 0x6fb0df)), lineWidth: width)
            }
        }
        .accessibilityHidden(true)
    }
}
