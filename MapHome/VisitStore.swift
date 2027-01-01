import AVFoundation
import Foundation
import ImageIO
import RoomPlan
import UIKit
import UniformTypeIdentifiers

/// Guarda os espaços em Documents/visitas/<id>/, somente no aparelho.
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

    /// Abrir e olhar não muda a ordem: só conta quando o conteúdo mudou.
    func save(_ updated: Visit) {
        var visit = updated
        if let index = visits.firstIndex(where: { $0.id == visit.id }) {
            if visits[index].hasSameContent(as: visit) { return }
            visit.modified = Date()
            visits[index] = visit
        } else {
            visit.modified = Date()
            visits.append(visit)
        }
        sort()
        attempt("Não foi possível salvar") {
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

    func delete(_ id: UUID) {
        attempt("Não foi possível apagar") {
            try FileManager.default.removeItem(at: root.appendingPathComponent(id.uuidString))
            visits.removeAll { $0.id == id }
        }
    }

    // MARK: - Fotos e vídeos

    func mediaURL(_ name: String, visit: UUID) -> URL {
        mediaFolder(visit).appendingPathComponent(name)
    }

    func addPhoto(_ data: Data, to visit: UUID) async throws -> MediaItem {
        let id = UUID()
        let item = MediaItem(id: id, file: "\(id.uuidString).jpg", isVideo: false)
        let folder = try preparedMediaFolder(visit)
        try await Task.detached(priority: .userInitiated) {
            try MediaFiles.writeJPEG(from: data, maxSide: 3200, to: folder.appendingPathComponent(item.file))
            try MediaFiles.writeJPEG(from: data, maxSide: 500, to: folder.appendingPathComponent(item.thumbnail))
        }.value
        return item
    }

    /// Move o vídeo de uma pasta temporária para a pasta do espaço.
    func addVideo(from source: URL, to visit: UUID) async throws -> MediaItem {
        let id = UUID()
        let type = source.pathExtension.isEmpty ? "mov" : source.pathExtension.lowercased()
        let item = MediaItem(id: id, file: "\(id.uuidString).\(type)", isVideo: true)
        let folder = try preparedMediaFolder(visit)
        let target = folder.appendingPathComponent(item.file)
        try await Task.detached(priority: .userInitiated) {
            try FileManager.default.copyItem(at: source, to: target)
            try? FileManager.default.removeItem(at: source)
        }.value
        // Sem miniatura o vídeo continua funcionando; aparece só o ícone.
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: target))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 500, height: 500)
        if let frame = try? await generator.image(at: .zero).image,
           let data = UIImage(cgImage: frame).jpegData(compressionQuality: 0.8) {
            try? data.write(to: folder.appendingPathComponent(item.thumbnail), options: .atomic)
        }
        return item
    }

    func removeFiles(of items: [MediaItem], visit: UUID) {
        for item in items {
            try? FileManager.default.removeItem(at: mediaURL(item.file, visit: visit))
            try? FileManager.default.removeItem(at: mediaURL(item.thumbnail, visit: visit))
        }
    }

    private func mediaFolder(_ visit: UUID) -> URL {
        root.appendingPathComponent(visit.uuidString, isDirectory: true)
            .appendingPathComponent("midia", isDirectory: true)
    }

    private func preparedMediaFolder(_ visit: UUID) throws -> URL {
        let url = mediaFolder(visit)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    // MARK: - Arquivos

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
        sort()
        if unreadable > 0 {
            errorMessage = unreadable == 1
                ? "Um espaço não pôde ser lido. Os arquivos dele continuam no aparelho."
                : "\(unreadable) espaços não puderam ser lidos. Os arquivos deles continuam no aparelho."
        }
    }

    private func sort() {
        visits.sort { $0.lastChange > $1.lastChange }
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

enum MediaFiles {
    /// Reduz a foto e já grava na orientação certa.
    static func writeJPEG(from data: Data, maxSide: Int, to url: URL) throws {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxSide,
        ]
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
              let target = CGImageDestinationCreateWithURL(
                url as CFURL, UTType.jpeg.identifier as CFString, 1, nil
              ) else { throw CocoaError(.fileReadCorruptFile) }
        let quality: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: 0.85]
        CGImageDestinationAddImage(target, image, quality as CFDictionary)
        guard CGImageDestinationFinalize(target) else { throw CocoaError(.fileWriteUnknown) }
    }
}
