import Foundation
import RoomPlan
import simd

/// Converte o resultado 3D do RoomPlan na planta 2D do app.
enum PlanBuilder {

    /// Cômodos do mesmo escaneamento já compartilham o sistema de coordenadas.
    static func build(from rooms: [CapturedRoom]) -> FloorPlan {
        build(
            rooms: rooms,
            walls: rooms.flatMap { $0.walls },
            doors: rooms.flatMap { $0.doors },
            windows: rooms.flatMap { $0.windows },
            openings: rooms.flatMap { $0.openings },
            objects: rooms.flatMap { $0.objects }
        )
    }

    static func build(from structure: CapturedStructure) -> FloorPlan {
        build(
            rooms: structure.rooms,
            walls: structure.walls,
            doors: structure.doors,
            windows: structure.windows,
            openings: structure.openings,
            objects: structure.objects
        )
    }

    private static func build(
        rooms: [CapturedRoom],
        walls: [CapturedRoom.Surface],
        doors: [CapturedRoom.Surface],
        windows: [CapturedRoom.Surface],
        openings: [CapturedRoom.Surface],
        objects: [CapturedRoom.Object]
    ) -> FloorPlan {
        // O eixo do escaneamento depende de como o celular estava apontado no
        // início; giramos tudo para as paredes ficarem retas no papel.
        let angle = Geometry.dominantAngle(of: walls.map { segment($0, angle: 0) })

        // Altura do chão de cada andar, para saber onde começam janelas e armários.
        var floors: [Int: Double] = [:]
        for wall in walls {
            let base = baseHeight(wall.transform, wall.dimensions)
            floors[wall.story] = min(floors[wall.story] ?? base, base)
        }
        func elevation(_ transform: simd_float4x4, _ dimensions: simd_float3, _ story: Int) -> Double? {
            guard let floor = floors[story] else { return nil }
            let value = baseHeight(transform, dimensions) - floor
            return value < 0.1 ? 0 : value
        }

        return FloorPlan(
            rooms: numbered(rooms.enumerated().map { planRoom($0.element, index: $0.offset, angle: angle) }),
            walls: walls.map { segment($0, angle: angle) },
            doors: doors.map { segment($0, angle: angle) },
            windows: windows.map { window in
                var result = segment(window, angle: angle)
                result.bottom = elevation(window.transform, window.dimensions, window.story)
                return result
            },
            openings: openings.map { segment($0, angle: angle) },
            items: objects.map { object in
                var result = planItem(object, angle: angle)
                result.bottom = elevation(object.transform, object.dimensions, object.story)
                return result
            }
        )
    }

    private static func baseHeight(_ transform: simd_float4x4, _ dimensions: simd_float3) -> Double {
        Double(transform.columns.3.y - dimensions.y / 2)
    }

    /// Dois quartos viram "Quarto 1" e "Quarto 2", para dar para distinguir.
    private static func numbered(_ rooms: [PlanRoom]) -> [PlanRoom] {
        var totals: [String: Int] = [:]
        for room in rooms { totals[room.name, default: 0] += 1 }
        var used: [String: Int] = [:]
        return rooms.map { room in
            guard totals[room.name, default: 0] > 1 else { return room }
            used[room.name, default: 0] += 1
            var result = room
            result.name = "\(room.name) \(used[room.name, default: 1])"
            return result
        }
    }

    // MARK: - Geometria

    /// Leva um ponto local para o mundo e projeta no chão (X/Z), já girado.
    private static func project(_ local: simd_float3, _ transform: simd_float4x4, angle: Double) -> PlanPoint {
        let world = transform * simd_float4(local.x, local.y, local.z, 1)
        let x = Double(world.x)
        let y = Double(world.z)
        return PlanPoint(
            x: x * cos(angle) + y * sin(angle),
            y: -x * sin(angle) + y * cos(angle)
        )
    }

    private static func segment(_ surface: CapturedRoom.Surface, angle: Double) -> PlanSegment {
        let half = surface.dimensions.x / 2
        return PlanSegment(
            id: surface.identifier,
            a: project(simd_float3(-half, 0, 0), surface.transform, angle: angle),
            b: project(simd_float3(half, 0, 0), surface.transform, angle: angle),
            height: Double(surface.dimensions.y),
            story: surface.story
        )
    }

    private static func planItem(_ object: CapturedRoom.Object, angle: Double) -> PlanItem {
        let halfX = object.dimensions.x / 2
        let halfZ = object.dimensions.z / 2
        let corners: [simd_float3] = [
            simd_float3(-halfX, 0, -halfZ),
            simd_float3(halfX, 0, -halfZ),
            simd_float3(halfX, 0, halfZ),
            simd_float3(-halfX, 0, halfZ),
        ]
        let description = describe(object.category)
        return PlanItem(
            id: object.identifier,
            name: description.name,
            isFixture: description.isFixture,
            corners: corners.map { project($0, object.transform, angle: angle) },
            width: Double(object.dimensions.x),
            depth: Double(object.dimensions.z),
            height: Double(object.dimensions.y),
            story: object.story
        )
    }

    private static func planRoom(_ room: CapturedRoom, index: Int, angle: Double) -> PlanRoom {
        let outlines: [[PlanPoint]] = room.floors.map { floor in
            var corners: [simd_float3] = floor.polygonCorners
            if corners.count < 3 {
                let halfX = floor.dimensions.x / 2
                let halfY = floor.dimensions.y / 2
                corners = [
                    simd_float3(-halfX, -halfY, 0),
                    simd_float3(halfX, -halfY, 0),
                    simd_float3(halfX, halfY, 0),
                    simd_float3(-halfX, halfY, 0),
                ]
            }
            return corners.map { project($0, floor.transform, angle: angle) }
        }

        let area = outlines.map { Geometry.polygonArea($0) }.reduce(0, +)
        let walls = room.walls.map { segment($0, angle: angle) }
        var reference: [PlanPoint] = outlines.flatMap { $0 }
        if reference.isEmpty { reference = walls.flatMap { [$0.a, $0.b] } }

        return PlanRoom(
            id: room.identifier,
            name: roomName(room, index: index),
            area: area > 0 ? area : nil,
            ceilingHeight: walls.map { $0.height }.max(),
            outlines: outlines,
            center: average(reference),
            story: room.story
        )
    }

    private static func average(_ points: [PlanPoint]) -> PlanPoint {
        guard !points.isEmpty else { return PlanPoint(x: 0, y: 0) }
        let count = Double(points.count)
        return PlanPoint(
            x: points.map { $0.x }.reduce(0, +) / count,
            y: points.map { $0.y }.reduce(0, +) / count
        )
    }

    // MARK: - Nomes

    private static func roomName(_ room: CapturedRoom, index: Int) -> String {
        for section in room.sections {
            switch section.label {
            case .livingRoom: return "Sala"
            case .kitchen: return "Cozinha"
            case .diningRoom: return "Sala de jantar"
            case .bedroom: return "Quarto"
            case .bathroom: return "Banheiro"
            default: continue
            }
        }
        return "Cômodo \(index + 1)"
    }

    private static func describe(_ category: CapturedRoom.Object.Category) -> (name: String, isFixture: Bool) {
        switch category {
        case .bathtub: return ("Banheira", true)
        case .fireplace: return ("Lareira", true)
        case .sink: return ("Pia", true)
        case .stairs: return ("Escada", true)
        case .toilet: return ("Vaso", true)
        case .bed: return ("Cama", false)
        case .chair: return ("Cadeira", false)
        case .dishwasher: return ("Lava-louças", false)
        case .oven: return ("Forno", false)
        case .refrigerator: return ("Geladeira", false)
        case .sofa: return ("Sofá", false)
        case .storage: return ("Armário", false)
        case .stove: return ("Fogão", false)
        case .table: return ("Mesa", false)
        case .television: return ("TV", false)
        case .washerDryer: return ("Lavadora", false)
        @unknown default: return ("Objeto", false)
        }
    }
}
