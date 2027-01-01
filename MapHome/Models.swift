import Foundation

// Os campos novos são opcionais de propósito: assim os arquivos gravados pela
// versão 0.1 continuam sendo lidos.

/// Ponto da planta, em metros, visto de cima.
struct PlanPoint: Codable, Hashable {
    var x: Double
    var y: Double

    func distance(to other: PlanPoint) -> Double { hypot(other.x - x, other.y - y) }

    func moved(_ dx: Double, _ dy: Double) -> PlanPoint { PlanPoint(x: x + dx, y: y + dy) }
}

/// Retângulo reto que envolve alguns pontos.
struct PlanBounds: Hashable {
    var minX: Double
    var minY: Double
    var maxX: Double
    var maxY: Double

    init?(_ points: [PlanPoint]) {
        guard let first = points.first else { return nil }
        minX = first.x
        maxX = first.x
        minY = first.y
        maxY = first.y
        for point in points {
            minX = min(minX, point.x)
            maxX = max(maxX, point.x)
            minY = min(minY, point.y)
            maxY = max(maxY, point.y)
        }
    }

    var width: Double { maxX - minX }
    var depth: Double { maxY - minY }
    var center: PlanPoint { PlanPoint(x: (minX + maxX) / 2, y: (minY + maxY) / 2) }

    func contains(_ point: PlanPoint) -> Bool {
        point.x >= minX && point.x <= maxX && point.y >= minY && point.y <= maxY
    }
}

/// Parede, porta, janela ou vão.
struct PlanSegment: Codable, Hashable, Identifiable {
    var id: UUID
    var a: PlanPoint
    var b: PlanPoint
    var height: Double
    var story: Int
    /// Altura da base em relação ao chão (janelas).
    var bottom: Double?
    /// Medida digitada pelo usuário.
    var correctedLength: Double?
    /// O que o LiDAR mediu, guardado quando o desenho se ajusta a uma correção.
    var scannedLength: Double?
    /// No planejamento, a parede onde a porta ou janela está.
    var hostID: UUID?

    var length: Double { a.distance(to: b) }
    /// O número que aparece na planta.
    var measure: Double { correctedLength ?? scannedLength ?? length }
    var lidarLength: Double { scannedLength ?? length }
    var middle: PlanPoint { PlanPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2) }

    func hasSameLine(as other: PlanSegment) -> Bool {
        a.distance(to: other.a) < 0.01 && b.distance(to: other.b) < 0.01
    }
}

/// Objeto reconhecido no escaneamento ou colocado no planejamento.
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
    var bottom: Double?
    var round: Bool?

    var isRound: Bool { round == true }

    var center: PlanPoint { PlanBounds(corners)?.center ?? PlanPoint(x: 0, y: 0) }

    /// Direção da largura, em radianos.
    var angle: Double {
        guard corners.count >= 2 else { return 0 }
        return atan2(corners[1].y - corners[0].y, corners[1].x - corners[0].x)
    }

    /// Contorno usado para desenhar e para conferir se cabe.
    var outline: [PlanPoint] {
        guard isRound else { return corners }
        let middle = center
        return (0..<28).map { step in
            let turn = Double(step) / 28 * 2 * Double.pi
            return PlanPoint(x: middle.x + width / 2 * cos(turn), y: middle.y + width / 2 * sin(turn))
        }
    }

    mutating func place(center: PlanPoint, width: Double, depth: Double, angle: Double) {
        self.width = width
        self.depth = depth
        corners = PlanItem.rectangle(center: center, width: width, depth: depth, angle: angle)
    }

    mutating func move(_ dx: Double, _ dy: Double) {
        corners = corners.map { $0.moved(dx, dy) }
    }

    static func rectangle(center: PlanPoint, width: Double, depth: Double, angle: Double) -> [PlanPoint] {
        let signs: [(Double, Double)] = [(-1, -1), (1, -1), (1, 1), (-1, 1)]
        return signs.map { sign in
            let x = sign.0 * width / 2
            let y = sign.1 * depth / 2
            return PlanPoint(
                x: center.x + x * cos(angle) - y * sin(angle),
                y: center.y + x * sin(angle) + y * cos(angle)
            )
        }
    }
}

struct PlanRoom: Codable, Hashable, Identifiable {
    var id: UUID
    var name: String
    /// Área medida pelo LiDAR.
    var area: Double?
    /// Pé-direito medido pelo LiDAR.
    var ceilingHeight: Double?
    var outlines: [[PlanPoint]]
    var center: PlanPoint
    var story: Int
    var correctedWidth: Double?
    var correctedDepth: Double?
    var correctedHeight: Double?
    var scannedWidth: Double?
    var scannedDepth: Double?
    var notes: String?

    var bounds: PlanBounds? { PlanBounds(outlines.flatMap { $0 }) }
    var lidarWidth: Double? { scannedWidth ?? bounds?.width }
    var lidarDepth: Double? { scannedDepth ?? bounds?.depth }
    var width: Double? { correctedWidth ?? lidarWidth }
    var depth: Double? { correctedDepth ?? lidarDepth }
    var height: Double? { correctedHeight ?? ceilingHeight }

    var isCorrected: Bool {
        correctedWidth != nil || correctedDepth != nil || correctedHeight != nil
    }

    /// A área acompanha as correções de largura e comprimento.
    var measuredArea: Double? {
        guard var result = area else { return nil }
        if let corrected = correctedWidth, let scanned = lidarWidth, scanned > 0 { result *= corrected / scanned }
        if let corrected = correctedDepth, let scanned = lidarDepth, scanned > 0 { result *= corrected / scanned }
        return result
    }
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
        rooms.compactMap { $0.measuredArea }.reduce(0, +)
    }

    /// Do maior para o menor; o número de cada cômodo segue esta ordem.
    var roomsBySize: [PlanRoom] {
        rooms.sorted { ($0.measuredArea ?? 0) > ($1.measuredArea ?? 0) }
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

    var structurePoints: [PlanPoint] {
        var points: [PlanPoint] = []
        for segment in walls + doors + windows + openings {
            points.append(segment.a)
            points.append(segment.b)
        }
        for room in rooms {
            for outline in room.outlines { points += outline }
        }
        return points
    }

    var allPoints: [PlanPoint] {
        structurePoints + items.flatMap { $0.corners }
    }
}

/// Cópia da planta onde o usuário testa móveis e paredes. O escaneamento não muda.
struct Project: Codable, Hashable {
    var walls: [PlanSegment]
    var doors: [PlanSegment]
    var windows: [PlanSegment]
    var openings: [PlanSegment]
    var items: [PlanItem] = []

    init(plan: FloorPlan) {
        walls = plan.walls
        doors = plan.doors
        windows = plan.windows
        openings = plan.openings
        editHoles { hole in
            hole.hostID = Geometry.host(of: hole, in: plan.walls)
        }
    }

    mutating func editHoles(_ change: (inout PlanSegment) -> Void) {
        for index in doors.indices { change(&doors[index]) }
        for index in windows.indices { change(&windows[index]) }
        for index in openings.indices { change(&openings[index]) }
    }

    mutating func removeHoles(where remove: (PlanSegment) -> Bool) {
        doors.removeAll(where: remove)
        windows.removeAll(where: remove)
        openings.removeAll(where: remove)
    }

    /// Abrir o planejamento sem mexer em nada não conta como planejamento.
    func isUntouched(comparedTo plan: FloorPlan) -> Bool {
        guard items.isEmpty, walls.count == plan.walls.count else { return false }
        return zip(walls, plan.walls).allSatisfy { $0.id == $1.id && $0.hasSameLine(as: $1) }
    }

    func applied(to plan: FloorPlan) -> FloorPlan {
        FloorPlan(rooms: plan.rooms, walls: walls, doors: doors, windows: windows, openings: openings, items: items)
    }
}

struct MediaItem: Codable, Hashable, Identifiable {
    var id = UUID()
    var file: String
    var isVideo: Bool
    /// Sem cômodo, pertence ao imóvel em geral.
    var roomID: UUID?
    var date = Date()

    var thumbnail: String { "\(id.uuidString)-mini.jpg" }

    static func summary(_ media: [MediaItem]) -> String {
        let videos = media.filter { $0.isVideo }.count
        let photos = media.count - videos
        var parts: [String] = []
        if photos > 0 { parts.append(Format.count(photos, "foto", "fotos")) }
        if videos > 0 { parts.append(Format.count(videos, "vídeo", "vídeos")) }
        return parts.joined(separator: " e ")
    }
}

struct Visit: Codable, Hashable, Identifiable {
    enum Kind: String, Codable {
        case full
        case room
    }

    var id = UUID()
    var name: String
    var date = Date()
    var notes = ""
    var plan = FloorPlan()
    var kind: Kind?
    var modified: Date?
    var media: [MediaItem]?
    /// Planta como o LiDAR mediu. Só existe depois da primeira correção.
    var scan: FloorPlan?
    var project: Project?

    var isSingleRoom: Bool { kind == .room }
    var lastChange: Date { modified ?? date }
    var allMedia: [MediaItem] { media ?? [] }

    func media(of room: UUID?) -> [MediaItem] {
        allMedia.filter { $0.roomID == room }
    }

    func hasSameContent(as other: Visit) -> Bool {
        var copy = self
        copy.modified = other.modified
        return copy == other
    }
}

enum Format {
    private static let locale = Locale(identifier: "pt_BR")

    static func number(_ value: Double, _ digits: Int = 2) -> String {
        String(format: "%.\(digits)f", locale: locale, value)
    }

    static func meters(_ value: Double) -> String { number(value) + " m" }

    static func area(_ value: Double) -> String { number(value, 1) + " m²" }

    static func count(_ value: Int, _ one: String, _ many: String) -> String {
        "\(value) \(value == 1 ? one : many)"
    }

    /// Lê "2,10" ou "2.10". Só aceita medidas possíveis, em metros.
    static func parse(_ text: String) -> Double? {
        let clean = text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
        guard let value = Double(clean), value >= 0.1, value <= 50 else { return nil }
        return value
    }
}
