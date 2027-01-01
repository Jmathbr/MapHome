import AVFoundation
import AVKit
import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

// MARK: - Câmera e galeria

enum CameraMode: String, Identifiable {
    case photo
    case video

    var id: String { rawValue }
}

private enum CameraResult {
    case photo(UIImage)
    case video(URL)
}

private struct CameraPicker: UIViewControllerRepresentable {
    let mode: CameraMode
    let onFinish: (CameraResult?) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onFinish: onFinish) }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        switch mode {
        case .photo:
            picker.mediaTypes = [UTType.image.identifier]
        case .video:
            picker.mediaTypes = [UTType.movie.identifier]
            picker.cameraCaptureMode = .video
            picker.videoQuality = .typeHigh
        }
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        private let onFinish: (CameraResult?) -> Void

        init(onFinish: @escaping (CameraResult?) -> Void) {
            self.onFinish = onFinish
        }

        func imagePickerController(
            _ picker: UIImagePickerController,
            didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
        ) {
            if let url = info[.mediaURL] as? URL {
                onFinish(.video(url))
            } else if let image = info[.originalImage] as? UIImage {
                onFinish(.photo(image))
            } else {
                onFinish(nil)
            }
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            onFinish(nil)
        }
    }
}

/// Vídeo vindo da galeria, copiado para uma pasta temporária.
private struct MovieFile: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { movie in
            SentTransferredFile(movie.url)
        } importing: { received in
            let type = received.file.pathExtension.isEmpty ? "mov" : received.file.pathExtension
            let copy = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString)
                .appendingPathExtension(type)
            try FileManager.default.copyItem(at: received.file, to: copy)
            return MovieFile(url: copy)
        }
    }
}

/// Três botões: tirar foto, gravar vídeo e trazer da galeria.
struct MediaAdder: View {
    @EnvironmentObject private var store: VisitStore
    let visitID: UUID
    let onAdd: ([MediaItem]) -> Void

    @State private var camera: CameraMode?
    @State private var showsGallery = false
    @State private var picked: [PhotosPickerItem] = []
    @State private var isLoading = false
    @State private var problem: String?

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                option("Tirar foto", icon: "camera") { openCamera(.photo) }
                option("Gravar vídeo", icon: "video") { openCamera(.video) }
                option("Da galeria", icon: "photo.on.rectangle") { showsGallery = true }
            }
            .disabled(isLoading)
            if isLoading { ProgressView("Guardando…") }
            if let problem {
                Text(problem).font(.system(size: 14)).foregroundStyle(Theme.error)
            }
        }
        .fullScreenCover(item: $camera) { mode in
            CameraPicker(mode: mode) { result in
                camera = nil
                if let result { Task { await keep(result) } }
            }
            .ignoresSafeArea()
        }
        .photosPicker(
            isPresented: $showsGallery, selection: $picked,
            maxSelectionCount: 30, matching: .any(of: [.images, .videos])
        )
        .onChange(of: picked) { _, items in
            guard !items.isEmpty else { return }
            picked = []
            Task { await keep(items) }
        }
    }

    private func option(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Theme.onTape)
                    .frame(width: 42, height: 42)
                    .background(Theme.tape, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .padding(.horizontal, 4)
            .frame(maxWidth: .infinity, minHeight: 94)
            .cardSurface(20)
        }
        .buttonStyle(PressStyle())
    }

    private func openCamera(_ mode: CameraMode) {
        problem = nil
        guard UIImagePickerController.isSourceTypeAvailable(.camera) else {
            problem = "A câmera não está disponível agora."
            return
        }
        Task {
            guard await AVCaptureDevice.requestAccess(for: .video) else {
                problem = "Libere a câmera em Ajustes › Apps › Metragem."
                return
            }
            camera = mode
        }
    }

    private func keep(_ result: CameraResult) async {
        isLoading = true
        defer { isLoading = false }
        do {
            switch result {
            case .photo(let image):
                guard let data = image.jpegData(compressionQuality: 0.95) else {
                    throw CocoaError(.fileReadCorruptFile)
                }
                onAdd([try await store.addPhoto(data, to: visitID)])
            case .video(let url):
                onAdd([try await store.addVideo(from: url, to: visitID)])
            }
        } catch {
            problem = "Não foi possível guardar: \(error.localizedDescription)"
        }
    }

    private func keep(_ items: [PhotosPickerItem]) async {
        isLoading = true
        defer { isLoading = false }
        problem = nil
        var added: [MediaItem] = []
        var failed = 0
        for item in items {
            do {
                if item.supportedContentTypes.contains(where: { $0.conforms(to: .movie) }) {
                    guard let movie = try await item.loadTransferable(type: MovieFile.self) else {
                        throw CocoaError(.fileReadUnknown)
                    }
                    added.append(try await store.addVideo(from: movie.url, to: visitID))
                } else {
                    guard let data = try await item.loadTransferable(type: Data.self) else {
                        throw CocoaError(.fileReadUnknown)
                    }
                    added.append(try await store.addPhoto(data, to: visitID))
                }
            } catch {
                failed += 1
            }
        }
        if failed > 0 {
            problem = failed == 1 ? "1 arquivo não pôde ser trazido." : "\(failed) arquivos não puderam ser trazidos."
        }
        if !added.isEmpty { onAdd(added) }
    }
}

// MARK: - Miniaturas

struct MediaThumbnail: View {
    @EnvironmentObject private var store: VisitStore
    let item: MediaItem
    let visitID: UUID
    var caption: String?
    var isHighlighted = false
    @State private var image: UIImage?

    var body: some View {
        Theme.soft
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if let image {
                    Image(uiImage: image).resizable().scaledToFill()
                } else {
                    Image(systemName: item.isVideo ? "video" : "photo").foregroundStyle(Theme.muted)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(alignment: .bottomLeading) { label }
            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .task(id: item.id) {
                image = UIImage(contentsOfFile: store.mediaURL(item.thumbnail, visit: visitID).path)
            }
    }

    @ViewBuilder
    private var label: some View {
        if item.isVideo || caption != nil {
            HStack(spacing: 4) {
                if item.isVideo { Image(systemName: "play.fill").font(.system(size: 9)) }
                Text(caption ?? "vídeo").lineLimit(1)
            }
            .font(.system(size: 12, weight: isHighlighted ? .semibold : .regular))
            .foregroundStyle(isHighlighted ? Theme.onTape : .white)
            .padding(.horizontal, 8)
            .padding(.vertical, 2)
            .background(isHighlighted ? Theme.tape : Color.black.opacity(0.7), in: Capsule())
            .padding(6)
        }
    }
}

let mediaColumns = [GridItem](repeating: GridItem(.flexible(), spacing: 8), count: 3)

/// Grade de fotos e vídeos. Tocar abre em tela cheia.
struct MediaGrid: View {
    @Binding var visit: Visit
    let items: [MediaItem]
    var showsRoom = false
    @State private var opened: MediaItem?

    var body: some View {
        Group {
            if items.isEmpty {
                Text("Nenhuma foto ou vídeo ainda.")
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.muted)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                LazyVGrid(columns: mediaColumns, spacing: 8) {
                    ForEach(items) { item in
                        Button { opened = item } label: {
                            MediaThumbnail(
                                item: item, visitID: visit.id,
                                caption: showsRoom ? visit.roomName(item.roomID) : nil
                            )
                        }
                        .buttonStyle(PressStyle())
                        .accessibilityLabel("Abrir \(item.isVideo ? "vídeo" : "foto") de \(visit.roomName(item.roomID))")
                    }
                }
            }
        }
        .fullScreenCover(item: $opened) { item in
            MediaViewer(visit: $visit, ids: items.map { $0.id }, selected: item.id)
        }
    }
}

extension Visit {
    func roomName(_ id: UUID?) -> String {
        plan.rooms.first { $0.id == id }?.name ?? "Geral"
    }
}

// MARK: - Tela cheia

struct MediaViewer: View {
    @EnvironmentObject private var store: VisitStore
    @Environment(\.dismiss) private var dismiss
    @Binding var visit: Visit
    @State private var ids: [UUID]
    @State private var selected: UUID
    @State private var confirmsDelete = false

    init(visit: Binding<Visit>, ids: [UUID], selected: UUID) {
        _visit = visit
        _ids = State(initialValue: ids)
        _selected = State(initialValue: selected)
    }

    private var items: [MediaItem] {
        ids.compactMap { id in visit.allMedia.first { $0.id == id } }
    }
    private var current: MediaItem? { items.first { $0.id == selected } }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button("Fechar") { dismiss() }
                Spacer()
                Text(visit.roomName(current?.roomID)).fontWeight(.semibold).lineLimit(1)
                Spacer()
                Button("Apagar") { confirmsDelete = true }
            }
            .buttonStyle(.bordered)
            .padding()

            TabView(selection: $selected) {
                ForEach(items) { item in
                    MediaPage(item: item, url: store.mediaURL(item.file, visit: visit.id), isCurrent: item.id == selected)
                        .tag(item.id)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))

            HStack {
                if !visit.isSingleRoom { roomMenu }
                Spacer()
                if let position = items.firstIndex(where: { $0.id == selected }) {
                    Text("\(position + 1) de \(items.count)").foregroundStyle(.white.opacity(0.7))
                }
            }
            .padding()
        }
        .foregroundStyle(.white)
        .tint(.white)
        .background(Color(hex: 0x0b0f11).ignoresSafeArea())
        .confirmationDialog("Apagar este arquivo?", isPresented: $confirmsDelete, titleVisibility: .visible) {
            Button("Apagar", role: .destructive) { remove() }
        } message: {
            Text("Ele sai do Metragem. Se veio da galeria, a original continua lá.")
        }
    }

    private var roomMenu: some View {
        Menu {
            Button("Geral, sem cômodo") { assign(nil) }
            ForEach(visit.plan.rooms) { room in
                Button(room.name) { assign(room.id) }
            }
        } label: {
            Label(visit.roomName(current?.roomID), systemImage: "tag")
        }
        .buttonStyle(.bordered)
    }

    private func assign(_ room: UUID?) {
        guard let index = visit.media?.firstIndex(where: { $0.id == selected }) else { return }
        visit.media?[index].roomID = room
    }

    private func remove() {
        guard let item = current else { return }
        let remaining = items.filter { $0.id != item.id }
        let position = items.firstIndex { $0.id == item.id } ?? 0
        visit.media?.removeAll { $0.id == item.id }
        store.removeFiles(of: [item], visit: visit.id)
        ids.removeAll { $0 == item.id }
        if remaining.isEmpty {
            dismiss()
        } else {
            selected = remaining[min(position, remaining.count - 1)].id
        }
    }
}

private struct MediaPage: View {
    let item: MediaItem
    let url: URL
    let isCurrent: Bool
    @State private var image: UIImage?
    @State private var player: AVPlayer?

    var body: some View {
        ZStack {
            if item.isVideo {
                if let player { VideoPlayer(player: player) }
            } else if let image {
                Image(uiImage: image).resizable().scaledToFit()
            } else {
                ProgressView().tint(.white)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: item.id) {
            if item.isVideo {
                player = AVPlayer(url: url)
            } else {
                image = UIImage(contentsOfFile: url.path)
            }
        }
        .onChange(of: isCurrent) { _, visible in
            if !visible { player?.pause() }
        }
        .onDisappear { player?.pause() }
    }
}

// MARK: - Guardar e escolher o cômodo

/// Recebe fotos e vídeos e pergunta de qual cômodo são. Cada um é opcional.
struct AddMediaSheet: View {
    @EnvironmentObject private var store: VisitStore
    @Environment(\.dismiss) private var dismiss
    @Binding var visit: Visit
    let onDone: (String) -> Void

    @State private var pending: [MediaItem] = []
    @State private var marked: Set<UUID> = []
    @State private var isSaved = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if pending.isEmpty { chooser } else { sorter }
            }
            .padding(20)
            .padding(.top, 12)
        }
        .interactiveDismissDisabled(!pending.isEmpty)
        .onDisappear {
            if !isSaved { store.removeFiles(of: pending, visit: visit.id) }
        }
    }

    @ViewBuilder
    private var chooser: some View {
        SheetTitle(
            title: "Fotos e vídeos",
            text: visit.isSingleRoom ? "Ficam guardados neste cômodo." : "Depois você escolhe o cômodo."
        )
        MediaAdder(visitID: visit.id) { added in
            if visit.isSingleRoom {
                var items = added
                for index in items.indices { items[index].roomID = visit.plan.rooms.first?.id }
                finish(items)
            } else {
                pending = added
                marked = added.count == 1 ? [added[0].id] : []
            }
        }
        Button("Cancelar") { dismiss() }.buttonStyle(PlainWideStyle())
    }

    @ViewBuilder
    private var sorter: some View {
        SheetTitle(
            title: pending.count > 1 ? "De qual cômodo são?" : "De qual cômodo é?",
            text: pending.count > 1
                ? "Tudo já fica no imóvel. Se quiser, marque as fotos e toque no cômodo."
                : "Já fica no imóvel. Se quiser, toque no cômodo."
        )
        LazyVGrid(columns: mediaColumns, spacing: 8) {
            ForEach(pending) { item in
                Button { toggle(item.id) } label: {
                    MediaThumbnail(
                        item: item, visitID: visit.id,
                        caption: item.roomID.map { visit.roomName($0) }, isHighlighted: item.roomID != nil
                    )
                    .overlay {
                        if marked.contains(item.id) {
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .strokeBorder(Theme.tape, lineWidth: 4)
                        }
                    }
                    .overlay(alignment: .topTrailing) {
                        if marked.contains(item.id) {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 22))
                                .foregroundStyle(Theme.onTape, Theme.tape)
                                .padding(6)
                        }
                    }
                }
                .buttonStyle(PressStyle())
                .accessibilityAddTraits(marked.contains(item.id) ? .isSelected : [])
            }
        }
        if pending.count > 1 {
            Button(marked.count == pending.count ? "Desmarcar todas" : "Marcar todas") {
                marked = marked.count == pending.count ? [] : Set(pending.map { $0.id })
            }
            .buttonStyle(PlainWideStyle())
        }
        Text("Cômodo").font(.system(size: 17, weight: .semibold))
        ChipFlow() {
            Chip(title: "Geral") { assign(nil) }
            ForEach(visit.plan.rooms) { room in
                Chip(title: room.name) { assign(room.id) }
            }
        }
        .disabled(marked.isEmpty)
        .opacity(marked.isEmpty ? 0.45 : 1)

        Button("Guardar") { finish(pending) }.buttonStyle(MainButtonStyle())
        Button("Cancelar") { dismiss() }.buttonStyle(PlainWideStyle())
    }

    private func toggle(_ id: UUID) {
        if marked.contains(id) { marked.remove(id) } else { marked.insert(id) }
    }

    private func assign(_ room: UUID?) {
        for index in pending.indices where marked.contains(pending[index].id) {
            pending[index].roomID = room
        }
        marked = []
    }

    private func finish(_ items: [MediaItem]) {
        isSaved = true
        visit.media = visit.allMedia + items
        onDone(items.count == 1 ? "Guardado." : "\(items.count) arquivos guardados.")
        dismiss()
    }
}

struct SheetTitle: View {
    let title: String
    var text: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.system(size: 26, weight: .bold)).tracking(-0.6)
            if let text { Text(text).font(.system(size: 14)).foregroundStyle(Theme.muted) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct Chip: View {
    let title: String
    var isOn = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 14))
                .lineLimit(1)
                .foregroundStyle(isOn ? Theme.card : Theme.ink)
                .padding(.horizontal, 15)
                .frame(minHeight: 38)
                .background(isOn ? Theme.ink : Theme.card, in: Capsule())
                .overlay { Capsule().strokeBorder(Theme.edge) }
        }
        .buttonStyle(PressStyle())
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// Coloca os botões lado a lado e quebra a linha quando falta espaço.
struct ChipFlow: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 320
        return CGSize(width: width, height: arrange(width: width, subviews: subviews).height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let places = arrange(width: bounds.width, subviews: subviews).places
        for (subview, place) in zip(subviews, places) {
            subview.place(
                at: CGPoint(x: bounds.minX + place.minX, y: bounds.minY + place.minY),
                proposal: ProposedViewSize(place.size)
            )
        }
    }

    private func arrange(width: CGFloat, subviews: Subviews) -> (places: [CGRect], height: CGFloat) {
        var places: [CGRect] = []
        var x: CGFloat = 0
        var y: CGFloat = 0
        var row: CGFloat = 0
        for subview in subviews {
            var size = subview.sizeThatFits(.unspecified)
            size.width = min(size.width, width)
            if x > 0, x + size.width > width {
                x = 0
                y += row + spacing
                row = 0
            }
            places.append(CGRect(origin: CGPoint(x: x, y: y), size: size))
            x += size.width + spacing
            row = max(row, size.height)
        }
        return (places, y + row)
    }
}
