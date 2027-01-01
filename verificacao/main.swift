import Foundation

// Confere as contas da planta. Roda no GitHub, em Linux, sem precisar de iPhone.

var failures = 0

func check(_ name: String, _ condition: Bool, _ detail: @autoclosure () -> String = "") {
    print((condition ? "ok      " : "FALHOU  ") + name + (condition ? "" : "  " + detail()))
    if !condition { failures += 1 }
}

func near(_ a: Double?, _ b: Double, _ tolerance: Double = 0.01) -> Bool {
    guard let a else { return false }
    return abs(a - b) < tolerance
}

func point(_ x: Double, _ y: Double) -> PlanPoint { PlanPoint(x: x, y: y) }

func wall(_ ax: Double, _ ay: Double, _ bx: Double, _ by: Double, height: Double = 2.6) -> PlanSegment {
    PlanSegment(id: UUID(), a: point(ax, ay), b: point(bx, by), height: height, story: 0)
}

func room(_ name: String, _ x: Double, _ y: Double, _ width: Double, _ depth: Double) -> PlanRoom {
    PlanRoom(
        id: UUID(), name: name, area: width * depth, ceilingHeight: 2.6,
        outlines: [[point(x, y), point(x + width, y), point(x + width, y + depth), point(x, y + depth)]],
        center: point(x + width / 2, y + depth / 2), story: 0
    )
}

func item(_ name: String, _ x: Double, _ y: Double, _ width: Double, _ depth: Double) -> PlanItem {
    var result = PlanItem(
        id: UUID(), name: name, isFixture: false, corners: [], width: width, depth: depth, height: 0.8, story: 0
    )
    result.place(center: point(x + width / 2, y + depth / 2), width: width, depth: depth, angle: 0)
    return result
}

/// Sala e cozinha lado a lado, separadas por uma parede de 12 cm, com os
/// pequenos desvios de um escaneamento real. Quarto embaixo.
func sample() -> Visit {
    var plan = FloorPlan()
    plan.rooms = [room("Sala", 0, 0, 4.2, 3.8), room("Cozinha", 4.32, 0.03, 2.8, 3.75), room("Quarto", 0.02, 3.92, 7.08, 3)]
    plan.walls = [
        wall(0, 0, 4.21, 0.01), wall(4.31, 0.02, 7.12, 0.03), wall(0, 0, 0.01, 3.8),
        wall(4.26, 0, 4.27, 3.8), wall(7.12, 0.03, 7.11, 3.78), wall(0, 3.86, 7.1, 3.87),
        wall(0, 3.92, 0.02, 6.92), wall(7.1, 3.92, 7.1, 6.92), wall(0, 6.92, 7.1, 6.92),
    ]
    plan.doors = [wall(4.265, 1, 4.265, 1.8, height: 2.1)]
    plan.windows = [wall(1.2, 0, 2.8, 0, height: 1.1)]
    plan.openings = [wall(5, 3.86, 6, 3.86, height: 2.2)]
    plan.items = [item("Sofá", 0.1, 2.8, 2, 0.9), item("TV", 1.5, 0.05, 1.2, 0.2), item("Geladeira", 6.4, 0.1, 0.65, 0.7)]
    return Visit(name: "Teste", plan: plan, kind: .full)
}

// MARK: - Arquivos antigos

let oldJSON = """
{"id":"6F9619FF-8B86-D011-B42D-00CF4FC964FF","name":"Apê","date":700000000,"notes":"ok","plan":{
"rooms":[{"id":"7F9619FF-8B86-D011-B42D-00CF4FC964FF","name":"Sala","area":12.5,"ceilingHeight":2.6,
"outlines":[[{"x":0,"y":0},{"x":5,"y":0},{"x":5,"y":2.5},{"x":0,"y":2.5}]],"center":{"x":2.5,"y":1.25},"story":0}],
"walls":[{"id":"8F9619FF-8B86-D011-B42D-00CF4FC964FF","a":{"x":0,"y":0},"b":{"x":5,"y":0},"height":2.6,"story":0}],
"doors":[],"windows":[],"openings":[],
"items":[{"id":"9F9619FF-8B86-D011-B42D-00CF4FC964FF","name":"Mesa","isFixture":false,
"corners":[{"x":1,"y":1},{"x":2,"y":1},{"x":2,"y":2},{"x":1,"y":2}],"width":1,"depth":1,"height":0.7,"story":0}]}}
"""
do {
    let old = try JSONDecoder().decode(Visit.self, from: Data(oldJSON.utf8))
    check("lê visita da versão 0.1", old.plan.rooms.count == 1 && near(old.plan.totalArea, 12.5) && !old.isSingleRoom)
    let again = try JSONDecoder().decode(Visit.self, from: JSONEncoder().encode(old))
    check("grava e lê de novo", again == old)
} catch {
    check("lê visita da versão 0.1", false, "\(error)")
}

// MARK: - Correções

var visit = sample()
let original = visit
let living = visit.plan.rooms[0].id
Corrections.setRoom(living, .width, to: 5, in: &visit)
check("sala com 5,00 no desenho", near(visit.plan.rooms[0].bounds?.width, 5), "\(visit.plan.rooms[0].bounds?.width ?? 0)")
check("área acompanha", near(visit.plan.rooms[0].measuredArea, 5 * 3.8))
check("parede da sala mostra 5,00", near(visit.plan.walls[0].measure, 5) && near(visit.plan.walls[0].length, 5, 0.03))
check("outros cômodos mostram o LiDAR", near(visit.plan.rooms[1].width, 2.8) && near(visit.plan.rooms[2].width, 7.08))
check("parede entre os cômodos mantém a espessura", near(
    (visit.plan.rooms[1].bounds?.minX ?? 0) - (visit.plan.rooms[0].bounds?.maxX ?? 0), 0.12, 0.03
))
check("móveis continuam dentro", zip(visit.plan.items, [0, 0, 1]).allSatisfy { item, index in
    guard let bounds = visit.plan.rooms[index].bounds else { return false }
    return item.corners.allSatisfy { bounds.contains($0) }
})
check("móveis não mudam de tamanho", zip(visit.plan.items, original.plan.items).allSatisfy {
    near(PlanBounds($0.corners)?.width, $1.width) && near(PlanBounds($0.corners)?.depth, $1.depth)
})
check("porta não fica mais larga", visit.plan.doors[0].length <= original.plan.doors[0].length + 0.001)
check("porta continua na parede", Geometry.host(of: visit.plan.doors[0], in: visit.plan.walls) == visit.plan.walls[3].id)
Corrections.setRoom(living, .width, to: nil, in: &visit)
check("volta ao LiDAR", visit.plan.walls.indices.allSatisfy {
    visit.plan.walls[$0].hasSameLine(as: original.plan.walls[$0]) && visit.plan.walls[$0].correctedLength == nil
} && near(visit.plan.totalArea, original.plan.totalArea, 0.0001))

Corrections.setWall(visit.plan.walls[0].id, to: 4.5, in: &visit)
check("corrigir a parede corrige o cômodo", visit.plan.rooms[0].correctedWidth == 4.5)
Corrections.setWall(visit.plan.walls[0].id, to: nil, in: &visit)
check("apagar na parede apaga no cômodo", visit.plan.rooms[0].correctedWidth == nil)

for value in [0.5, 1.5, 12, 40] {
    Corrections.setRoom(living, .width, to: value, in: &visit)
    check("medida fora do real (\(value)) não embaralha", visit.plan.rooms.allSatisfy {
        ($0.bounds?.width ?? 0) > 0.2 && ($0.bounds?.depth ?? 0) > 0.2
    })
    Corrections.setRoom(living, .width, to: nil, in: &visit)
}
Corrections.setRoom(living, .depth, to: 4, in: &visit)
Corrections.setRoom(living, .height, to: 2.8, in: &visit)
check("comprimento", near(visit.plan.rooms[0].bounds?.depth, 4))
check("pé-direito no 3D", near(Geometry.height(of: visit.plan.walls[0], rooms: visit.plan.rooms), 2.8))
visit = sample()

// MARK: - 3D

let pieces = Geometry.pieces(of: visit.plan.walls[3], height: 2.6, in: visit.plan)
check("parede com porta tem 3 blocos e a porta",
      pieces.filter { $0.kind == .wall }.count == 3 && pieces.filter { $0.kind == .door }.count == 1, "\(pieces)")
let glass = Geometry.pieces(of: visit.plan.walls[0], height: 2.6, in: visit.plan).filter { $0.kind == .glass }
check("janela não encosta no chão", glass.count == 1 && near(glass.first?.bottom, 1))

// MARK: - Planejamento

MainActor.assumeIsolated {
    var visit = sample()
    let planner = Planner(plan: visit.plan, project: nil, story: 0)
    check("abrir o planejamento não conta", planner.result == nil)
    planner.add(.circle, around: point(2, 2), prefersFreeSpot: true)
    let table = planner.selectedItem
    check("círculo num lugar livre", table.map { planner.clash(of: $0) == nil } ?? false)
    check("planejamento existe", planner.result != nil)
    planner.undo()
    check("desfazer", planner.result == nil && planner.history.isEmpty)

    planner.add(.rectangle, around: point(2, 1.5), prefersFreeSpot: false)
    planner.rename(planner.selection ?? UUID(), to: "M")
    planner.rename(planner.selection ?? UUID(), to: "Mesa")
    check("nome conta como uma mudança", planner.history.count == 2 && planner.selectedItem?.name == "Mesa")
    check("pegar o móvel", planner.startDrag(at: point(2, 1.5), corner: nil, tolerance: 0.1))
    planner.drag(by: point(0.52, 0.31))
    planner.endDrag()
    check("arrastar", near(planner.selectedItem?.center.x, 2.5, 0.03) && near(planner.selectedItem?.center.y, 1.8, 0.03))
    _ = planner.startDrag(at: point(0, 0), corner: 2, tolerance: 0.1)
    planner.drag(by: point(0.5, 0.25))
    planner.endDrag()
    check("puxar o canto", near(planner.selectedItem?.width, 1.5) && near(planner.selectedItem?.depth, 1.25))
    check("canto oposto parado", near(planner.selectedItem?.corners[0].x, 2, 0.03))
    planner.rotateSelection()
    check("girar", near(planner.selectedItem?.width, 1.25) && near(planner.selectedItem?.depth, 1.5))

    if var moved = planner.selectedItem {
        moved.place(center: point(4.26, 2), width: 1, depth: 1, angle: 0)
        check("atravessa parede", planner.clash(of: moved) == "Atravessa uma parede")
        moved.place(center: point(3.75, 1.9), width: 1, depth: 1, angle: 0)
        check("encostado na parede pode", planner.clash(of: moved) == nil, planner.clash(of: moved) ?? "")
        moved.id = UUID()
        moved.place(center: planner.selectedItem?.center ?? point(0, 0), width: 0.5, depth: 0.5, angle: 0)
        check("em cima de outro", planner.clash(of: moved) == "Em cima de: Mesa")
    }

    let between = visit.plan.walls[3]
    planner.selection = between.id
    check("retirar parede", planner.removeSelection() && planner.project.doors.isEmpty)
    check("só ela sai", planner.changes.gone.map { $0.id } == [between.id] && planner.changes.new.isEmpty)
    planner.undo()
    planner.resizeWall(visit.plan.walls[8].id, to: 5)
    let cut = planner.changes
    check("encurtar marca só o pedaço", cut.gone.count == 1 && near(cut.gone.first?.length, 2.1) && cut.new.isEmpty)
    planner.undo()
    planner.addWall(around: point(2, 5))
    check("parede nova entra", planner.changes.new.count == 1 && planner.changes.gone.isEmpty)
    planner.selection = between.id
    _ = planner.startDrag(at: between.middle, corner: nil, tolerance: 0.2)
    planner.drag(by: point(1, 0))
    planner.endDrag()
    check("parede leva a porta junto", near(planner.project.doors.first?.middle.x, 5.265, 0.05))
    planner.undo()

    visit.project = planner.result
    Corrections.setRoom(visit.plan.rooms[0].id, .width, to: 5, in: &visit)
    let after = Planner(plan: visit.plan, project: visit.project, story: 0)
    check("correção não cria mudança falsa", after.changes.gone.isEmpty && after.changes.new.count == 1,
          "\(after.changes.gone.count) \(after.changes.new.count)")
    check("parede nova mantém o tamanho", near(after.changes.new.first?.length, 2))
    check("móvel do plano continua na sala",
          after.project.items.first.map { visit.plan.rooms[0].bounds?.contains($0.center) ?? false } ?? false)
}

// MARK: - Texto

check("lê 2,10 e 2.10", Format.parse("2,10") == 2.1 && Format.parse(" 2.10 ") == 2.1)
check("recusa medida errada", Format.parse("abc") == nil && Format.parse("0") == nil && Format.parse("99") == nil)

print(failures == 0 ? "\nTudo certo." : "\n\(failures) falha(s).")
exit(failures == 0 ? 0 : 1)
