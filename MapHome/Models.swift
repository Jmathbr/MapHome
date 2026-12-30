import Foundation

/// Ponto da planta, em metros, visto de cima.
struct PlanPoint: Codable, Hashable {
    var x: Double
    var y: Double
}

/// Parede, porta, janela ou vão.
struct PlanSegment: Codable, Hashable, Identifiable {
    var id: UUID
    var a: PlanPoint
    var b: PlanPoint
    var height: Double
    var story: Int

    var length: Double { hypot(b.x - a.x, b.y - a.y) }
}

/// Objeto reconhecido no escaneamento.
struct PlanItem: Codable, Hashable, Identifiable {
    var id: UUID
    var name: String
    /// Louças, escada e lareira ficam no imóvel; o resto é móvel ou eletrodoméstico.
    var isFixture: Bool
    var corners: [PlanPoint]
    var width: Double
    var depth: Double
    var height: Double
    var story: Int
}

struct PlanRoom: Codable, Hashable, Identifiable {
    var id: UUID
    var name: String
    var area: Double?
    var ceilingHeight: Double?
    var outlines: [[PlanPoint]]
    var center: PlanPoint
    var story: Int
}

struct FloorPlan: Codable, Hashable {
    var rooms: [PlanRoom] = []
    var walls: [PlanSegment] = []
    var doors: [PlanSegment] = []
    var windows: [PlanSegment] = []
    var openings: [PlanSegment] = []
    var items: [PlanItem] = []

    var stories: [Int] {
        Set(walls.map { $0.story } + rooms.map { $0.story }).sorted()
    }

    var totalArea: Double {
        rooms.compactMap { $0.area }.reduce(0, +)
    }

    func filtered(story: Int) -> FloorPlan {
        FloorPlan(
            rooms: rooms.filter { $0.story == story },
            walls: walls.filter { $0.story == story },
            doors: doors.filter { $0.story == story },
            windows: windows.filter { $0.story == story },
            openings: openings.filter { $0.story == story },
            items: items.filter { $0.story == story }
        )
    }

    var allPoints: [PlanPoint] {
        var points: [PlanPoint] = []
        for segment in walls + doors + windows + openings {
            points.append(segment.a)
            points.append(segment.b)
        }
        for item in items { points += item.corners }
        for room in rooms {
            for outline in room.outlines { points += outline }
        }
        return points
    }
}

struct Visit: Codable, Hashable, Identifiable {
    var id = UUID()
    var name: String
    var date = Date()
    var notes = ""
    var plan = FloorPlan()
}

enum Format {
    private static let locale = Locale(identifier: "pt_BR")

    static func meters(_ value: Double) -> String {
        String(format: "%.2f m", locale: locale, value)
    }

    static func area(_ value: Double) -> String {
        String(format: "%.1f m²", locale: locale, value)
    }
}
