import Foundation
import RoomPlan

/// Guarda as visitas em Documents/visitas/<id>/, somente no aparelho.
@MainActor
final class VisitStore: ObservableObject {
    @Published private(set) var visits: [Visit] = []
    @Published var errorMessage: String?

    private let root = FileManager.default
        .urls(for: .documentDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("visitas", isDirectory: true)

    init() {
        load()
    }

    func save(_ visit: Visit) {
        if let index = visits.firstIndex(where: { $0.id == visit.id }) {
            visits[index] = visit
        } else {
            visits.insert(visit, at: 0)
        }
        attempt("Não foi possível salvar a visita") {
            let data = try JSONEncoder().encode(visit)
            try data.write(to: try folder(for: visit.id).appendingPathComponent("visita.json"), options: .atomic)
        }
    }

    /// Guarda os dados brutos, para refazer a planta sem voltar ao imóvel.
    func saveRawRooms(_ rooms: [CapturedRoom], for id: UUID) {
        attempt("Não foi possível salvar os dados do escaneamento") {
            let data = try JSONEncoder().encode(rooms)
            try data.write(to: try folder(for: id).appendingPathComponent("comodos.json"), options: .atomic)
        }
    }

    func saveModel(for id: UUID, export: (URL) throws -> Void) {
        attempt("A planta foi salva, mas o modelo 3D falhou") {
            let url = try folder(for: id).appendingPathComponent("modelo.usdz")
            try? FileManager.default.removeItem(at: url)
            try export(url)
        }
    }

    func modelURL(for id: UUID) -> URL? {
        let url = root.appendingPathComponent(id.uuidString).appendingPathComponent("modelo.usdz")
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    func delete(_ visit: Visit) {
        attempt("Não foi possível apagar a visita") {
            try FileManager.default.removeItem(at: root.appendingPathComponent(visit.id.uuidString))
            visits.removeAll { $0.id == visit.id }
        }
    }

    private func load() {
        let folders = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        var unreadable = 0
        for folder in folders {
            do {
                let data = try Data(contentsOf: folder.appendingPathComponent("visita.json"))
                visits.append(try JSONDecoder().decode(Visit.self, from: data))
            } catch {
                unreadable += 1
            }
        }
        visits.sort { $0.date > $1.date }
        if unreadable > 0 {
            errorMessage = "\(unreadable) visita(s) não puderam ser lidas."
        }
    }

    private func folder(for id: UUID) throws -> URL {
        let url = root.appendingPathComponent(id.uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func attempt(_ message: String, _ work: () throws -> Void) {
        do {
            try work()
        } catch {
            errorMessage = "\(message): \(error.localizedDescription)"
        }
    }
}
