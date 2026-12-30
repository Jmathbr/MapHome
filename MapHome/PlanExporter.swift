import SwiftUI
import UIKit

/// Gera os arquivos para compartilhar, com as mesmas camadas da tela.
@MainActor
enum PlanExporter {
    /// A4 em pontos.
    private static let pageSize = CGSize(width: 595, height: 842)

    /// Uma página por andar.
    static func pdf(_ visit: Visit, layers: PlanLayers) throws -> URL {
        let url = try temporaryURL(for: visit, fileExtension: "pdf")
        var box = CGRect(origin: .zero, size: pageSize)
        guard let pdf = CGContext(url as CFURL, mediaBox: &box, nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        for story in visit.plan.stories {
            ImageRenderer(content: page(visit, story: story, layers: layers)).render { _, draw in
                pdf.beginPDFPage(nil)
                draw(pdf)
                pdf.endPDFPage()
            }
        }
        pdf.closePDF()
        return url
    }

    static func png(_ visit: Visit, story: Int, layers: PlanLayers) throws -> URL {
        let url = try temporaryURL(for: visit, fileExtension: "png")
        let renderer = ImageRenderer(content: page(visit, story: story, layers: layers))
        renderer.scale = 3
        guard let data = renderer.uiImage?.pngData() else {
            throw CocoaError(.fileWriteUnknown)
        }
        try data.write(to: url, options: .atomic)
        return url
    }

    private static func page(_ visit: Visit, story: Int, layers: PlanLayers) -> some View {
        PlanPage(visit: visit, plan: visit.plan.filtered(story: story), story: story, layers: layers)
            .frame(width: pageSize.width, height: pageSize.height)
            .background(Color.white)
            .environment(\.colorScheme, .light)
    }

    private static func temporaryURL(for visit: Visit, fileExtension: String) throws -> URL {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent(visit.id.uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let safeName = visit.name
            .components(separatedBy: CharacterSet(charactersIn: "/\\:?%*|\"<>\n"))
            .joined(separator: "-")
            .prefix(60)
        return folder.appendingPathComponent("Planta - \(safeName)").appendingPathExtension(fileExtension)
    }
}

private struct PlanPage: View {
    let visit: Visit
    let plan: FloorPlan
    let story: Int
    let layers: PlanLayers

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(visit.name).font(.system(size: 18, weight: .bold))
            Text(subtitle).font(.system(size: 10))
            PlanCanvas(plan: plan, layers: layers)
            ForEach(plan.rooms) { room in
                Text(RoomSummary.text(for: room)).font(.system(size: 9))
            }
            Text("Medidas aproximadas, obtidas com o LiDAR do iPhone. Não substitui levantamento técnico.")
                .font(.system(size: 7))
        }
        .foregroundColor(.black)
        .padding(28)
    }

    private var subtitle: String {
        var parts = [visit.date.formatted(date: .numeric, time: .omitted)]
        if visit.plan.stories.count > 1 { parts.append("Andar \(story)") }
        if plan.totalArea > 0 { parts.append("Área interna: \(Format.area(plan.totalArea))") }
        return parts.joined(separator: " · ")
    }
}

enum RoomSummary {
    static func text(for room: PlanRoom) -> String {
        var parts = [room.name]
        if let area = room.area { parts.append(Format.area(area)) }
        if let height = room.ceilingHeight { parts.append("pé-direito \(Format.meters(height))") }
        return parts.joined(separator: " · ")
    }
}

struct ShareSheet: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
