import Foundation

enum RoomMeasure: String, CaseIterable, Identifiable {
    case width
    case depth
    case height

    var id: String { rawValue }

    var keyPath: WritableKeyPath<PlanRoom, Double?> {
        switch self {
        case .width: return \.correctedWidth
        case .depth: return \.correctedDepth
        case .height: return \.correctedHeight
        }
    }
}

/// Aplica as medidas digitadas. O que o usuário mediu manda; o que só o LiDAR
/// mediu cede um pouco para o desenho encaixar. Parte sempre da planta
/// escaneada, então apagar uma correção volta exatamente ao original.
enum Corrections {

    static func setRoom(_ id: UUID, _ measure: RoomMeasure, to value: Double?, in visit: inout Visit) {
        refit(&visit) { plan, scan in
            guard let index = plan.rooms.firstIndex(where: { $0.id == id }) else { return }
            apply(value, to: index, measure, plan: &plan, scan: scan)
        }
    }

    /// Corrigir uma parede corrige também o cômodo do qual ela é um lado inteiro.
    static func setWall(_ id: UUID, to value: Double?, in visit: inout Visit) {
        refit(&visit) { plan, scan in
            guard let index = plan.walls.firstIndex(where: { $0.id == id }) else { return }
            let old = plan.walls[index].correctedLength
            for measure in [RoomMeasure.width, .depth] {
                for room in plan.rooms.indices where sideWalls(of: room, measure, in: scan).contains(index) {
                    let current = plan.rooms[room][keyPath: measure.keyPath]
                    if current == nil || current == old {
                        apply(value, to: room, measure, plan: &plan, scan: scan)
                    }
                }
            }
            plan.walls[index].correctedLength = value
        }
    }

    /// Paredes inclinadas em relação à planta mudam só o número, não o desenho.
    static func canReshape(_ wall: PlanSegment) -> Bool {
        isHorizontal(wall) || isVertical(wall)
    }

    // MARK: - Correção

    private static func apply(
        _ value: Double?, to room: Int, _ measure: RoomMeasure, plan: inout FloorPlan, scan: FloorPlan
    ) {
        let old = plan.rooms[room][keyPath: measure.keyPath]
        if measure != .height {
            // Não mexe nas paredes que já foram corrigidas à mão com outro valor.
            for wall in sideWalls(of: room, measure, in: scan) {
                let current = plan.walls[wall].correctedLength
                if current == nil || current == old { plan.walls[wall].correctedLength = value }
            }
        }
        plan.rooms[room][keyPath: measure.keyPath] = value
    }

    /// Paredes que formam, sozinhas, um lado inteiro do cômodo.
    private static func sideWalls(of room: Int, _ measure: RoomMeasure, in scan: FloorPlan) -> [Int] {
        guard measure != .height, scan.rooms.indices.contains(room),
              let bounds = scan.rooms[room].bounds else { return [] }
        let tolerance = 0.2
        return scan.walls.indices.filter { index in
            let wall = scan.walls[index]
            guard wall.story == scan.rooms[room].story else { return false }
            let middle = wall.middle
            if measure == .width {
                guard isHorizontal(wall) else { return false }
                return abs(min(wall.a.x, wall.b.x) - bounds.minX) < tolerance
                    && abs(max(wall.a.x, wall.b.x) - bounds.maxX) < tolerance
                    && min(abs(middle.y - bounds.minY), abs(middle.y - bounds.maxY)) < tolerance
            }
            guard isVertical(wall) else { return false }
            return abs(min(wall.a.y, wall.b.y) - bounds.minY) < tolerance
                && abs(max(wall.a.y, wall.b.y) - bounds.maxY) < tolerance
                && min(abs(middle.x - bounds.minX), abs(middle.x - bounds.maxX)) < tolerance
        }
    }

    private static func isHorizontal(_ wall: PlanSegment) -> Bool {
        abs(wall.b.y - wall.a.y) <= abs(wall.b.x - wall.a.x) * 0.17
    }

    private static func isVertical(_ wall: PlanSegment) -> Bool {
        abs(wall.b.x - wall.a.x) <= abs(wall.b.y - wall.a.y) * 0.17
    }

    // MARK: - Desenho

    private static func refit(_ visit: inout Visit, change: (inout FloorPlan, FloorPlan) -> Void) {
        let scan = visit.scan ?? visit.plan
        let before = visit.plan
        var plan = visit.plan
        change(&plan, scan)
        guard plan != before, plan.rooms.count == scan.rooms.count, plan.walls.count == scan.walls.count else { return }

        for story in scan.stories {
            let map = PlaneMap(scan: scan, current: plan, story: story)
            redraw(&plan, from: scan, story: story, map: map)
            if var project = visit.project {
                let old = PlaneMap(scan: scan, current: before, story: story)
                move(&project, from: before, to: plan, story: story) { point in
                    map.apply(old.undo(point))
                }
                visit.project = project
            }
        }
        visit.scan = scan
        visit.plan = plan
    }

    private static func redraw(_ plan: inout FloorPlan, from scan: FloorPlan, story: Int, map: PlaneMap) {
        for index in plan.rooms.indices where plan.rooms[index].story == story {
            let original = scan.rooms[index]
            plan.rooms[index].outlines = original.outlines.map { outline in outline.map { map.apply($0) } }
            plan.rooms[index].center = map.apply(original.center)
            plan.rooms[index].scannedWidth = original.bounds?.width
            plan.rooms[index].scannedDepth = original.bounds?.depth
        }
        for index in plan.walls.indices where plan.walls[index].story == story {
            plan.walls[index].a = map.apply(scan.walls[index].a)
            plan.walls[index].b = map.apply(scan.walls[index].b)
            plan.walls[index].scannedLength = scan.walls[index].length
        }
        let apply: (PlanPoint) -> PlanPoint = { map.apply($0) }
        plan.doors = zip(plan.doors, scan.doors).map { $0.story == story ? stretch($1, apply) : $0 }
        plan.windows = zip(plan.windows, scan.windows).map { $0.story == story ? stretch($1, apply) : $0 }
        plan.openings = zip(plan.openings, scan.openings).map { $0.story == story ? stretch($1, apply) : $0 }

        let rooms = scan.rooms.filter { $0.story == story }.compactMap { $0.bounds }
        plan.items = zip(plan.items, scan.items).map { $0.story == story ? shift($1, rooms: rooms, apply) : $0 }
    }

    private static func move(
        _ project: inout Project, from old: FloorPlan, to new: FloorPlan, story: Int,
        _ apply: (PlanPoint) -> PlanPoint
    ) {
        for index in project.walls.indices where project.walls[index].story == story {
            let wall = project.walls[index]
            let position = old.walls.firstIndex { $0.id == wall.id }
            if let position, old.walls[position].hasSameLine(as: wall) {
                project.walls[index] = new.walls[position]
            } else {
                var moved = wall
                moved.a = apply(wall.a)
                moved.b = apply(wall.b)
                // Parede que o usuário criou mantém o comprimento que ele escolheu.
                project.walls[index] = position == nil ? resized(moved, to: wall.length) : moved
            }
        }
        project.editHoles { hole in
            if hole.story == story { hole = stretch(hole, apply) }
        }
        let rooms = old.rooms.filter { $0.story == story }.compactMap { $0.bounds }
        for index in project.items.indices where project.items[index].story == story {
            project.items[index] = shift(project.items[index], rooms: rooms, apply)
        }
    }

    /// Porta ou janela acompanha a parede, sem ficar mais larga.
    private static func stretch(_ hole: PlanSegment, _ apply: (PlanPoint) -> PlanPoint) -> PlanSegment {
        var moved = hole
        moved.a = apply(hole.a)
        moved.b = apply(hole.b)
        return moved.length > hole.length ? resized(moved, to: hole.length) : moved
    }

    private static func resized(_ segment: PlanSegment, to length: Double) -> PlanSegment {
        guard segment.length > 0 else { return segment }
        let middle = segment.middle
        let scale = length / segment.length / 2
        let dx = (segment.b.x - segment.a.x) * scale
        let dy = (segment.b.y - segment.a.y) * scale
        var result = segment
        result.a = middle.moved(-dx, -dy)
        result.b = middle.moved(dx, dy)
        return result
    }

    /// O móvel mantém o tamanho e a distância da parede mais próxima.
    private static func shift(
        _ item: PlanItem, rooms: [PlanBounds], _ apply: (PlanPoint) -> PlanPoint
    ) -> PlanItem {
        guard let bounds = PlanBounds(item.corners) else { return item }
        var anchor = bounds.center
        if let room = rooms.first(where: { $0.contains(bounds.center) }) {
            anchor.x = bounds.minX - room.minX <= room.maxX - bounds.maxX ? room.minX : room.maxX
            anchor.y = bounds.minY - room.minY <= room.maxY - bounds.maxY ? room.minY : room.maxY
        }
        let target = apply(anchor)
        var moved = item
        moved.move(target.x - anchor.x, target.y - anchor.y)
        return moved
    }

    // MARK: - Encaixe

    /// Leva a planta escaneada para a planta corrigida de um andar.
    struct PlaneMap {
        private let x: AxisMap
        private let y: AxisMap

        init(scan: FloorPlan, current: FloorPlan, story: Int) {
            x = Corrections.axis(.width, scan: scan, current: current, story: story)
            y = Corrections.axis(.depth, scan: scan, current: current, story: story)
        }

        func apply(_ point: PlanPoint) -> PlanPoint {
            PlanPoint(x: x.apply(point.x), y: y.apply(point.y))
        }

        func undo(_ point: PlanPoint) -> PlanPoint {
            PlanPoint(x: x.undo(point.x), y: y.undo(point.y))
        }
    }

    /// Função crescente, feita de trechos retos.
    struct AxisMap {
        var from: [Double]
        var to: [Double]

        func apply(_ value: Double) -> Double { AxisMap.convert(value, from, to) }
        func undo(_ value: Double) -> Double { AxisMap.convert(value, to, from) }

        private static func convert(_ value: Double, _ from: [Double], _ to: [Double]) -> Double {
            guard let first = from.first, let last = from.last, let end = to.last else { return value }
            if value <= first { return to[0] + value - first }
            for index in 1..<max(from.count, 1) where value <= from[index] {
                let size = from[index] - from[index - 1]
                guard size > 0.000001 else { return to[index] }
                let ratio = (value - from[index - 1]) / size
                return to[index - 1] + ratio * (to[index] - to[index - 1])
            }
            return end + value - last
        }
    }

    /// Diz quanto a distância entre duas linhas da planta deve mudar.
    private struct Link {
        var from: Int
        var to: Int
        var change: Double
        var weight: Double
    }

    private static func axis(_ measure: RoomMeasure, scan: FloorPlan, current: FloorPlan, story: Int) -> AxisMap {
        let isWidth = measure == .width
        func value(_ point: PlanPoint) -> Double { isWidth ? point.x : point.y }
        func low(_ bounds: PlanBounds) -> Double { isWidth ? bounds.minX : bounds.minY }
        func high(_ bounds: PlanBounds) -> Double { isWidth ? bounds.maxX : bounds.maxY }

        let rooms = scan.rooms.indices.filter { scan.rooms[$0].story == story }
        let walls = scan.walls.indices.filter { scan.walls[$0].story == story }

        // Junta as linhas quase iguais: no escaneamento real, as paredes nunca
        // ficam exatamente na mesma coordenada.
        var values: [Double] = []
        for index in rooms {
            if let bounds = scan.rooms[index].bounds { values += [low(bounds), high(bounds)] }
        }
        for index in walls where canReshape(scan.walls[index]) {
            values += [value(scan.walls[index].a), value(scan.walls[index].b)]
        }
        values.sort()
        var groups: [(low: Double, high: Double)] = []
        for item in values {
            if let last = groups.last, item - last.low <= 0.12 {
                groups[groups.count - 1].high = item
            } else {
                groups.append((low: item, high: item))
            }
        }
        guard groups.count > 1 else { return AxisMap(from: [], to: []) }

        func group(of item: Double) -> Int {
            groups.firstIndex { item <= $0.high + 0.000001 } ?? groups.count - 1
        }

        let strong = 10_000.0
        var links: [Link] = []
        func connect(_ start: Double, _ end: Double, corrected: Double?, weak: Double) {
            let from = group(of: start)
            let to = group(of: end)
            guard from != to else { return }
            links.append(Link(
                from: from, to: to,
                change: corrected.map { $0 - (end - start) } ?? 0,
                weight: corrected == nil ? weak : strong
            ))
        }

        for index in rooms {
            guard let bounds = scan.rooms[index].bounds else { continue }
            let room = current.rooms[index]
            connect(low(bounds), high(bounds),
                    corrected: isWidth ? room.correctedWidth : room.correctedDepth, weak: 1)
        }
        for index in walls {
            let wall = scan.walls[index]
            guard isWidth ? isHorizontal(wall) : isVertical(wall) else { continue }
            connect(min(value(wall.a), value(wall.b)), max(value(wall.a), value(wall.b)),
                    corrected: current.walls[index].correctedLength, weak: 0.05)
        }
        for index in 1..<groups.count {
            // Vão estreito é a espessura de uma parede: tenta não mexer.
            let gap = groups[index].low - groups[index - 1].high
            links.append(Link(from: index - 1, to: index, change: 0, weight: gap < 0.35 ? 50 : 0.001))
        }

        var shifts = [Double](repeating: 0, count: groups.count)
        for _ in groups.indices {
            shifts = solve(links, count: groups.count)
            // Uma medida muito fora do real não pode virar o desenho do avesso.
            var squeezed = false
            for index in 1..<groups.count {
                let gap = groups[index].low - groups[index - 1].high
                if gap + shifts[index] - shifts[index - 1] < 0.5 * gap {
                    links.append(Link(from: index - 1, to: index, change: -0.4 * gap, weight: strong * 10))
                    squeezed = true
                }
            }
            if !squeezed { break }
        }

        var map = AxisMap(from: [], to: [])
        for (index, group) in groups.enumerated() {
            map.from.append(group.low)
            map.to.append(group.low + shifts[index])
            if group.high > group.low {
                map.from.append(group.high)
                map.to.append(group.high + shifts[index])
            }
        }
        return map
    }

    /// Mínimos quadrados, com a primeira linha parada.
    private static func solve(_ links: [Link], count: Int) -> [Double] {
        var matrix = [[Double]](repeating: [Double](repeating: 0, count: count + 1), count: count)
        matrix[0][0] = 1
        for link in links {
            let weight = link.weight
            matrix[link.from][link.from] += weight
            matrix[link.to][link.to] += weight
            matrix[link.from][link.to] -= weight
            matrix[link.to][link.from] -= weight
            matrix[link.from][count] -= weight * link.change
            matrix[link.to][count] += weight * link.change
        }
        for column in 0..<count {
            var pivot = column
            for row in column..<count where abs(matrix[row][column]) > abs(matrix[pivot][column]) { pivot = row }
            matrix.swapAt(column, pivot)
            guard abs(matrix[column][column]) > 1e-12 else { continue }
            for row in 0..<count where row != column {
                let factor = matrix[row][column] / matrix[column][column]
                if factor == 0 { continue }
                for cell in column...count { matrix[row][cell] -= factor * matrix[column][cell] }
            }
        }
        return (0..<count).map { row in
            abs(matrix[row][row]) > 1e-12 ? matrix[row][count] / matrix[row][row] : 0
        }
    }
}
