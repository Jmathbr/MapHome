import Combine
import Foundation

struct CatalogItem: Identifiable {
    var name: String
    var width: Double
    var depth: Double
    var height: Double
    var isRound = false

    var id: String { name }
    var size: String { Planner.size(width: width, depth: depth, isRound: isRound) }

    static let rectangle = CatalogItem(name: "Móvel", width: 1, depth: 1, height: 0.8)
    static let circle = CatalogItem(name: "Móvel redondo", width: 1, depth: 1, height: 0.75, isRound: true)

    static let all: [CatalogItem] = [
        CatalogItem(name: "Cama de casal", width: 1.4, depth: 1.9, height: 0.55),
        CatalogItem(name: "Cama de solteiro", width: 0.9, depth: 1.9, height: 0.55),
        CatalogItem(name: "Sofá", width: 2, depth: 0.9, height: 0.8),
        CatalogItem(name: "Poltrona", width: 0.8, depth: 0.8, height: 0.85),
        CatalogItem(name: "Mesa de jantar", width: 1.6, depth: 0.9, height: 0.75),
        CatalogItem(name: "Mesa redonda", width: 1.1, depth: 1.1, height: 0.75, isRound: true),
        CatalogItem(name: "Escrivaninha", width: 1.2, depth: 0.6, height: 0.75),
        CatalogItem(name: "Cadeira", width: 0.45, depth: 0.5, height: 0.9),
        CatalogItem(name: "Armário", width: 1.8, depth: 0.6, height: 2.2),
        CatalogItem(name: "Estante", width: 1, depth: 0.35, height: 1.8),
        CatalogItem(name: "Pufe redondo", width: 0.5, depth: 0.5, height: 0.45, isRound: true),
        CatalogItem(name: "Rack de TV", width: 1.6, depth: 0.4, height: 0.5),
        CatalogItem(name: "Geladeira", width: 0.7, depth: 0.7, height: 1.75),
        CatalogItem(name: "Fogão", width: 0.6, depth: 0.6, height: 0.9),
        CatalogItem(name: "Lavadora", width: 0.6, depth: 0.65, height: 0.9),
    ]
}

/// Edição do planejamento. Trabalha em uma cópia; o escaneamento não muda.
@MainActor
final class Planner: ObservableObject {
    enum Comparison: Hashable { case current, planned, changes }

    @Published private(set) var project: Project
    @Published var selection: UUID?
    @Published var comparison: Comparison? {
        didSet { if comparison != nil { selection = nil } }
    }
    @Published private(set) var history: [Project] = []
    /// Aumenta a cada mudança concluída, para a tela salvar.
    @Published private(set) var revision = 0

    let plan: FloorPlan
    let story: Int
    private var grab: Grab?
    private var renaming: UUID?

    private struct Grab {
        var item: PlanItem?
        var wall: PlanSegment?
        var corner: Int?
        var before: Project
        var hasMoved = false
    }

    init(plan: FloorPlan, project: Project?, story: Int) {
        self.plan = plan
        self.project = project ?? Project(plan: plan)
        self.story = story
    }

    /// Planta do andar com o que está sendo planejado.
    var planned: FloorPlan { project.applied(to: plan).filtered(story: story) }
    var current: FloorPlan { plan.filtered(story: story) }

    var changes: WallChanges {
        WallChanges(from: current.walls, to: project.walls.filter { $0.story == story })
    }

    var selectedItem: PlanItem? { project.items.first { $0.id == selection } }
    var selectedWall: PlanSegment? { project.walls.first { $0.id == selection } }
    /// Nada para salvar enquanto nada mudou.
    var result: Project? { project.isUntouched(comparedTo: plan) ? nil : project }

    func clash(of item: PlanItem) -> String? {
        Geometry.clash(of: item, items: project.items, walls: project.walls)
    }

    nonisolated static func size(width: Double, depth: Double, isRound: Bool) -> String {
        isRound
            ? "Ø \(Format.meters(width))"
            : "\(Format.number(width)) × \(Format.meters(depth))"
    }

    // MARK: - Histórico

    private func change(_ work: (inout Project) -> Void) {
        remember(project)
        work(&project)
        renaming = nil
        revision += 1
    }

    private func remember(_ state: Project) {
        history.append(state)
        if history.count > 60 { history.removeFirst() }
    }

    func undo() {
        guard let previous = history.popLast() else { return }
        project = previous
        renaming = nil
        if selectedItem == nil, selectedWall == nil { selection = nil }
        revision += 1
    }

    // MARK: - Adicionar

    func add(_ model: CatalogItem, around center: PlanPoint, prefersFreeSpot: Bool) {
        var item = PlanItem(
            id: UUID(), name: model.name, isFixture: false, corners: [],
            width: model.width, depth: model.depth, height: model.height, story: story,
            bottom: 0, round: model.isRound ? true : nil
        )
        var spot = center
        if prefersFreeSpot, let free = Geometry.freeSpot(for: item, in: planned) { spot = free }
        item.place(center: spot, width: model.width, depth: model.depth, angle: 0)
        change { $0.items.append(item) }
        selection = item.id
    }

    func addWall(around center: PlanPoint) {
        let available = PlanBounds(current.structurePoints)?.width ?? 4
        let half = min(2, max(available / 2, 0.5)) / 2
        let height = current.walls.map { $0.height }.max() ?? 2.6
        let wall = PlanSegment(
            id: UUID(), a: center.moved(-half, 0), b: center.moved(half, 0), height: height, story: story
        )
        change { $0.walls.append(wall) }
        selection = wall.id
    }

    var missingItems: [PlanItem] {
        current.items.filter { item in !project.items.contains { $0.id == item.id } }
    }

    func bringScannedItems() {
        let missing = missingItems
        change { $0.items += missing }
    }

    func restart() {
        let fresh = Project(plan: plan)
        change { $0 = fresh }
        selection = nil
    }

    // MARK: - Editar

    /// Digitar um nome conta como uma mudança só.
    func rename(_ id: UUID, to name: String) {
        guard let index = project.items.firstIndex(where: { $0.id == id }) else { return }
        let clean = String(name.prefix(30))
        let final = clean.trimmingCharacters(in: .whitespaces).isEmpty ? "Móvel" : clean
        guard project.items[index].name != final else { return }
        if renaming != id {
            remember(project)
            renaming = id
        }
        project.items[index].name = final
        revision += 1
    }

    func rotateSelection() {
        guard let id = selection else { return }
        change { project in
            if let index = project.items.firstIndex(where: { $0.id == id }) {
                let item = project.items[index]
                project.items[index].place(
                    center: item.center, width: item.depth, depth: item.width, angle: item.angle
                )
            } else if let index = project.walls.firstIndex(where: { $0.id == id }) {
                let wall = project.walls[index]
                let middle = wall.middle
                let dx = (wall.b.x - wall.a.x) / 2
                let dy = (wall.b.y - wall.a.y) / 2
                project.walls[index].a = middle.moved(dy, -dx)
                project.walls[index].b = middle.moved(-dy, dx)
                project.walls[index].correctedLength = nil
                project.walls[index].scannedLength = nil
                project.removeHoles { $0.hostID == id }
            }
        }
    }

    func resizeItem(_ id: UUID, width: Double, depth: Double, height: Double) {
        change { project in
            guard let index = project.items.firstIndex(where: { $0.id == id }) else { return }
            let item = project.items[index]
            project.items[index].place(center: item.center, width: width, depth: depth, angle: item.angle)
            project.items[index].height = height
        }
    }

    func resizeWall(_ id: UUID, to length: Double) {
        change { project in
            guard let index = project.walls.firstIndex(where: { $0.id == id }),
                  project.walls[index].length > 0 else { return }
            var wall = project.walls[index]
            let scale = length / wall.length
            wall.b = PlanPoint(
                x: wall.a.x + (wall.b.x - wall.a.x) * scale,
                y: wall.a.y + (wall.b.y - wall.a.y) * scale
            )
            wall.correctedLength = nil
            wall.scannedLength = nil
            project.walls[index] = wall
            // Porta ou janela que não cabe mais na parede sai junto.
            project.removeHoles { hole in
                guard hole.hostID == id else { return false }
                let ends = [hole.a, hole.b].map { Geometry.position(of: $0, along: wall) }
                return ends.contains { $0 > length + 0.02 }
            }
        }
    }

    /// Devolve verdadeiro quando o que saiu foi uma parede.
    @discardableResult
    func removeSelection() -> Bool {
        guard let id = selection else { return false }
        let isWall = selectedWall != nil
        change { project in
            project.items.removeAll { $0.id == id }
            project.walls.removeAll { $0.id == id }
            if isWall { project.removeHoles { $0.hostID == id } }
        }
        selection = nil
        return isWall
    }

    // MARK: - Toque e arraste

    func hit(_ point: PlanPoint, tolerance: Double) -> UUID? {
        item(at: point, tolerance: tolerance)?.id ?? wall(at: point, tolerance: tolerance)?.id
    }

    private func item(at point: PlanPoint, tolerance: Double) -> PlanItem? {
        project.items.last { item in
            guard item.story == story else { return false }
            if Geometry.contains(item.outline, point) { return true }
            // Móveis muito pequenos na tela ganham uma folga para o dedo.
            return min(item.width, item.depth) < 2 * tolerance && item.center.distance(to: point) < tolerance
        }
    }

    private func wall(at point: PlanPoint, tolerance: Double) -> PlanSegment? {
        Planner.nearestWall(to: point, in: project.walls.filter { $0.story == story }, tolerance: tolerance)
    }

    nonisolated static func nearestWall(
        to point: PlanPoint, in walls: [PlanSegment], tolerance: Double
    ) -> PlanSegment? {
        walls
            .map { (wall: $0, distance: Geometry.distance(from: point, to: $0)) }
            .filter { $0.distance < tolerance }
            .min { $0.distance < $1.distance }?
            .wall
    }

    /// Paredes só se movem depois de selecionadas, para não sair do lugar sem querer.
    func startDrag(at point: PlanPoint, corner: Int?, tolerance: Double) -> Bool {
        guard comparison == nil else { return false }
        if let corner, let item = selectedItem {
            grab = Grab(item: item, corner: corner, before: project)
        } else if let wall = selectedWall, Geometry.distance(from: point, to: wall) < tolerance {
            grab = Grab(wall: wall, before: project)
        } else if let item = item(at: point, tolerance: tolerance) {
            grab = Grab(item: item, before: project)
        } else {
            return false
        }
        return true
    }

    func drag(by move: PlanPoint) {
        guard let start = grab else { return }
        grab?.hasMoved = true
        renaming = nil
        if let item = start.item {
            selection = item.id
            guard let index = project.items.firstIndex(where: { $0.id == item.id }) else { return }
            project.items[index] = start.corner.map { resized(item, corner: $0, by: move) } ?? moved(item, by: move)
        } else if let wall = start.wall {
            selection = wall.id
            let dx = snap(wall.a.x + move.x) - wall.a.x
            let dy = snap(wall.a.y + move.y) - wall.a.y
            // Parte sempre do começo do arraste, para portas e janelas irem junto.
            var updated = start.before
            if let index = updated.walls.firstIndex(where: { $0.id == wall.id }) {
                updated.walls[index].a = wall.a.moved(dx, dy)
                updated.walls[index].b = wall.b.moved(dx, dy)
            }
            updated.editHoles { hole in
                if hole.hostID == wall.id {
                    hole.a = hole.a.moved(dx, dy)
                    hole.b = hole.b.moved(dx, dy)
                }
            }
            project = updated
        }
    }

    func endDrag() {
        if let grab, grab.hasMoved, grab.before != project {
            remember(grab.before)
            revision += 1
        }
        grab = nil
    }

    private func snap(_ value: Double) -> Double { (value * 20).rounded() / 20 }

    private func moved(_ item: PlanItem, by move: PlanPoint) -> PlanItem {
        guard let bounds = PlanBounds(item.corners) else { return item }
        var result = item
        result.move(snap(bounds.minX + move.x) - bounds.minX, snap(bounds.minY + move.y) - bounds.minY)
        return result
    }

    /// Puxa um canto e deixa o canto oposto parado.
    private func resized(_ item: PlanItem, corner: Int, by move: PlanPoint) -> PlanItem {
        guard item.corners.count == 4, item.corners.indices.contains(corner) else { return item }
        let signX: Double = corner == 1 || corner == 2 ? 1 : -1
        let signY: Double = corner >= 2 ? 1 : -1
        let angle = item.angle
        let growX = signX * (move.x * cos(angle) + move.y * sin(angle))
        let growY = signY * (-move.x * sin(angle) + move.y * cos(angle))
        var width = min(max(snap(item.width + growX), 0.1), 10)
        var depth = min(max(snap(item.depth + growY), 0.1), 10)
        if item.isRound {
            let size = abs(growX) >= abs(growY) ? width : depth
            width = size
            depth = size
        }
        let fixed = item.corners[(corner + 2) % 4]
        let x = signX * width / 2
        let y = signY * depth / 2
        var result = item
        result.place(
            center: PlanPoint(
                x: fixed.x + x * cos(angle) - y * sin(angle),
                y: fixed.y + x * sin(angle) + y * cos(angle)
            ),
            width: width, depth: depth, angle: angle
        )
        return result
    }
}
