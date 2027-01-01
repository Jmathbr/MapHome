import Foundation

/// Contas da planta. Só usa Foundation, para poder ser testado fora do iPhone.
enum Geometry {

    /// Direção predominante das paredes, módulo 90°, ponderada pelo comprimento.
    static func dominantAngle(of walls: [PlanSegment]) -> Double {
        var sine = 0.0
        var cosine = 0.0
        for wall in walls {
            let angle = atan2(wall.b.y - wall.a.y, wall.b.x - wall.a.x)
            sine += wall.length * sin(4 * angle)
            cosine += wall.length * cos(4 * angle)
        }
        return atan2(sine, cosine) / 4
    }

    static func polygonArea(_ points: [PlanPoint]) -> Double {
        guard points.count >= 3 else { return 0 }
        var sum = 0.0
        for index in points.indices {
            let current = points[index]
            let next = points[(index + 1) % points.count]
            sum += current.x * next.y - next.x * current.y
        }
        return abs(sum) / 2
    }

    static func contains(_ polygon: [PlanPoint], _ point: PlanPoint) -> Bool {
        guard polygon.count >= 3 else { return false }
        var inside = false
        var previous = polygon[polygon.count - 1]
        for current in polygon {
            if (current.y > point.y) != (previous.y > point.y) {
                let ratio = (point.y - current.y) / (previous.y - current.y)
                if point.x < current.x + ratio * (previous.x - current.x) { inside.toggle() }
            }
            previous = current
        }
        return inside
    }

    static func distance(from point: PlanPoint, to segment: PlanSegment) -> Double {
        let dx = segment.b.x - segment.a.x
        let dy = segment.b.y - segment.a.y
        let square = dx * dx + dy * dy
        guard square > 0 else { return point.distance(to: segment.a) }
        let raw = ((point.x - segment.a.x) * dx + (point.y - segment.a.y) * dy) / square
        let t = min(max(raw, 0), 1)
        return point.distance(to: PlanPoint(x: segment.a.x + t * dx, y: segment.a.y + t * dy))
    }

    /// Posição de um ponto ao longo da parede, em metros a partir de `a`.
    static func position(of point: PlanPoint, along wall: PlanSegment) -> Double {
        let length = wall.length
        guard length > 0 else { return 0 }
        return ((point.x - wall.a.x) * (wall.b.x - wall.a.x) + (point.y - wall.a.y) * (wall.b.y - wall.a.y)) / length
    }

    static func areParallel(_ first: PlanSegment, _ second: PlanSegment) -> Bool {
        let lengths = first.length * second.length
        guard lengths > 0 else { return false }
        let cross = (first.b.x - first.a.x) * (second.b.y - second.a.y)
            - (first.b.y - first.a.y) * (second.b.x - second.a.x)
        return abs(cross) / lengths < 0.17
    }

    /// Parede em que a porta, janela ou vão está.
    static func host(of hole: PlanSegment, in walls: [PlanSegment]) -> UUID? {
        var best: UUID?
        var bestDistance = 0.25
        for wall in walls where wall.story == hole.story && areParallel(wall, hole) {
            let distance = Geometry.distance(from: hole.middle, to: wall)
            if distance < bestDistance {
                bestDistance = distance
                best = wall.id
            }
        }
        return best
    }

    // MARK: - Móveis

    /// Quanto dois polígonos convexos se sobrepõem; zero ou menos quando não se tocam.
    static func overlap(_ first: [PlanPoint], _ second: [PlanPoint]) -> Double {
        var smallest = Double.infinity
        for polygon in [first, second] {
            for index in polygon.indices {
                let current = polygon[index]
                let next = polygon[(index + 1) % polygon.count]
                let length = current.distance(to: next)
                guard length > 0.000001 else { continue }
                let axisX = (next.y - current.y) / length
                let axisY = (current.x - next.x) / length
                let one = first.map { $0.x * axisX + $0.y * axisY }
                let two = second.map { $0.x * axisX + $0.y * axisY }
                guard let minOne = one.min(), let maxOne = one.max(),
                      let minTwo = two.min(), let maxTwo = two.max() else { return 0 }
                smallest = min(smallest, min(maxOne, maxTwo) - max(minOne, minTwo))
                if smallest <= 0 { return smallest }
            }
        }
        return smallest.isFinite ? smallest : 0
    }

    /// Diz por que o móvel não cabe ali; nil quando cabe.
    static func clash(of item: PlanItem, items: [PlanItem], walls: [PlanSegment]) -> String? {
        let outline = item.outline
        for other in items where other.id != item.id && other.story == item.story {
            if overlap(outline, other.outline) > 0.03 { return "Em cima de: \(other.name)" }
        }
        // Encostar na parede pode; atravessar, não.
        var core = item
        core.place(
            center: item.center,
            width: max(item.width - 0.12, 0.02),
            depth: max(item.depth - 0.12, 0.02),
            angle: item.angle
        )
        let shape = core.outline
        for wall in walls where wall.story == item.story {
            let direction = atan2(wall.b.y - wall.a.y, wall.b.x - wall.a.x)
            let strip = PlanItem.rectangle(center: wall.middle, width: wall.length, depth: 0.02, angle: direction)
            if overlap(shape, strip) > 0 { return "Atravessa uma parede" }
        }
        return nil
    }

    /// Procura um lugar livre, começando pelo maior cômodo.
    static func freeSpot(for item: PlanItem, in plan: FloorPlan) -> PlanPoint? {
        for room in plan.roomsBySize where room.story == item.story {
            guard let bounds = room.bounds else { continue }
            var y = bounds.minY + item.depth / 2 + 0.1
            while y <= bounds.maxY - item.depth / 2 {
                var x = bounds.minX + item.width / 2 + 0.1
                while x <= bounds.maxX - item.width / 2 {
                    var candidate = item
                    candidate.place(center: PlanPoint(x: x, y: y), width: item.width, depth: item.depth, angle: 0)
                    let isInside = candidate.corners.allSatisfy { corner in
                        room.outlines.contains { contains($0, corner) }
                    }
                    if isInside, clash(of: candidate, items: plan.items, walls: plan.walls) == nil {
                        return candidate.center
                    }
                    x += 0.15
                }
                y += 0.15
            }
        }
        return nil
    }

    // MARK: - Paredes em 3D

    struct WallPiece: Hashable {
        enum Kind { case wall, glass, door }

        var start: Double
        var end: Double
        var bottom: Double
        var top: Double
        var kind: Kind
    }

    /// Divide a parede em blocos, deixando o espaço de portas, janelas e vãos.
    static func pieces(of wall: PlanSegment, height: Double, in plan: FloorPlan) -> [WallPiece] {
        struct Hole {
            var start: Double
            var end: Double
            var bottom: Double
            var top: Double
            var kind: WallPiece.Kind?
        }

        func hole(_ segment: PlanSegment, kind: WallPiece.Kind?) -> Hole? {
            guard segment.story == wall.story, areParallel(segment, wall),
                  distance(from: segment.middle, to: wall) < 0.25 else { return nil }
            let one = position(of: segment.a, along: wall)
            let two = position(of: segment.b, along: wall)
            let start = max(min(one, two), 0)
            let end = min(max(one, two), wall.length)
            guard end - start > 0.05 else { return nil }
            var bottom = 0.0
            var top = segment.height > 0.3 ? segment.height : 2.1
            if kind == .glass {
                bottom = segment.bottom ?? max(2.1 - segment.height, 0.2)
                top = bottom + segment.height
            }
            top = min(top, height)
            bottom = min(max(bottom, 0), top)
            return Hole(start: start, end: end, bottom: bottom, top: top, kind: kind)
        }

        var holes = plan.doors.compactMap { hole($0, kind: .door) }
        holes += plan.windows.compactMap { hole($0, kind: .glass) }
        holes += plan.openings.compactMap { hole($0, kind: nil) }
        holes.sort { $0.start < $1.start }

        var result: [WallPiece] = []
        func add(_ start: Double, _ end: Double, _ bottom: Double, _ top: Double, _ kind: WallPiece.Kind) {
            guard end - start > 0.005, top - bottom > 0.005 else { return }
            result.append(WallPiece(start: start, end: end, bottom: bottom, top: top, kind: kind))
        }

        var cursor = 0.0
        for hole in holes {
            let start = max(hole.start, cursor)
            guard hole.end > start else { continue }
            add(cursor, start, 0, height, .wall)
            add(start, hole.end, 0, hole.bottom, .wall)
            add(start, hole.end, hole.top, height, .wall)
            if let kind = hole.kind { add(start, hole.end, hole.bottom, hole.top, kind) }
            cursor = hole.end
        }
        add(cursor, wall.length, 0, height, .wall)
        return result
    }

    /// Altura da parede no 3D: vale o pé-direito corrigido do cômodo vizinho, se houver.
    static func height(of wall: PlanSegment, rooms: [PlanRoom]) -> Double {
        let scanned = wall.height > 0.3 ? wall.height : 2.6
        let near = rooms.filter { room in
            guard room.story == wall.story, let bounds = room.bounds else { return false }
            let middle = wall.middle
            return middle.x > bounds.minX - 0.25 && middle.x < bounds.maxX + 0.25
                && middle.y > bounds.minY - 0.25 && middle.y < bounds.maxY + 0.25
        }
        guard near.contains(where: { $0.correctedHeight != nil }) else { return scanned }
        return near.compactMap { $0.height }.max() ?? scanned
    }
}

/// O que sai, o que entra e o que fica no planejamento.
struct WallChanges: Hashable {
    var gone: [PlanSegment] = []
    var new: [PlanSegment] = []
    var kept: [PlanSegment] = []

    var isEmpty: Bool { gone.isEmpty && new.isEmpty }

    init() {}

    init(from current: [PlanSegment], to planned: [PlanSegment]) {
        for wall in planned {
            guard let original = current.first(where: { $0.id == wall.id }) else {
                new.append(wall)
                continue
            }
            if wall.hasSameLine(as: original) {
                kept.append(original)
            } else if let range = WallChanges.range(of: wall, on: original) {
                // Só mudou de comprimento: marca apenas o pedaço.
                let whole = (0.0, original.length)
                gone += WallChanges.subtract(range, from: whole).map { WallChanges.cut(original, $0) }
                new += WallChanges.subtract(whole, from: range).map { WallChanges.cut(original, $0) }
                let shared = (max(range.0, whole.0), min(range.1, whole.1))
                if shared.1 - shared.0 > 0.01 { kept.append(WallChanges.cut(original, shared)) }
            } else {
                gone.append(original)
                new.append(wall)
            }
        }
        for wall in current where !planned.contains(where: { $0.id == wall.id }) {
            gone.append(wall)
        }
    }

    /// Trecho de `wall` medido sobre a linha de `original`, se as duas estiverem na mesma linha.
    private static func range(of wall: PlanSegment, on original: PlanSegment) -> (Double, Double)? {
        let length = original.length
        guard length > 0 else { return nil }
        let dx = (original.b.x - original.a.x) / length
        let dy = (original.b.y - original.a.y) / length
        for point in [wall.a, wall.b] {
            let away = abs((point.x - original.a.x) * dy - (point.y - original.a.y) * dx)
            if away > 0.02 { return nil }
        }
        let one = Geometry.position(of: wall.a, along: original)
        let two = Geometry.position(of: wall.b, along: original)
        return (min(one, two), max(one, two))
    }

    private static func subtract(_ hole: (Double, Double), from whole: (Double, Double)) -> [(Double, Double)] {
        if hole.1 <= whole.0 || hole.0 >= whole.1 { return [whole] }
        var result: [(Double, Double)] = []
        if hole.0 > whole.0 + 0.01 { result.append((whole.0, hole.0)) }
        if hole.1 < whole.1 - 0.01 { result.append((hole.1, whole.1)) }
        return result
    }

    private static func cut(_ wall: PlanSegment, _ range: (Double, Double)) -> PlanSegment {
        let length = wall.length
        func point(_ distance: Double) -> PlanPoint {
            PlanPoint(
                x: wall.a.x + (wall.b.x - wall.a.x) * distance / length,
                y: wall.a.y + (wall.b.y - wall.a.y) * distance / length
            )
        }
        return PlanSegment(id: wall.id, a: point(range.0), b: point(range.1), height: wall.height, story: wall.story)
    }
}
