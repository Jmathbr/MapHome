import QuickLook
import SwiftUI

private struct SharedFile: Identifiable {
    let url: URL
    var id: URL { url }
}

struct VisitDetailView: View {
    private enum Sheet: Identifiable {
        case room(UUID)
        case wall(PlanSegment)
        case media

        var id: String {
            switch self {
            case .room(let id): return "room-\(id)"
            case .wall(let wall): return "wall-\(wall.id)"
            case .media: return "media"
            }
        }
    }

    @EnvironmentObject private var store: VisitStore
    @EnvironmentObject private var preferences: Preferences
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme

    @State private var visit: Visit
    @State private var story: Int
    @State private var mode: PlanMode
    @State private var viewport = Viewport()
    @State private var centerRequest = 0
    @State private var showsData = false
    @State private var showsLayers = false
    @State private var isPlanning = false
    @State private var sheet: Sheet?
    @State private var sharedFile: SharedFile?
    @State private var previewURL: URL?
    @State private var toast: String?
    @State private var isRenaming = false
    @State private var newName = ""
    @State private var confirmsDelete = false
    @State private var isDeleted = false

    init(visit: Visit, start: PlanMode) {
        _visit = State(initialValue: visit)
        _story = State(initialValue: visit.plan.stories.first ?? 0)
        _mode = State(initialValue: start)
    }

    private var plan: FloorPlan { visit.plan.filtered(story: story) }
    private var palette: PlanPalette { .screen(scheme) }

    var body: some View {
        Group {
            if isPlanning {
                PlannerView(visit: $visit, story: story) { isPlanning = false }
            } else {
                main
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .sheet(item: $sheet) { sheet in
            content(of: sheet).sheetStyle()
        }
        .sheet(item: $sharedFile) { ShareSheet(url: $0.url) }
        .quickLookPreview($previewURL)
        .alert("Mudar o nome", isPresented: $isRenaming) {
            TextField("Nome", text: $newName)
            Button("Cancelar", role: .cancel) {}
            Button("Salvar") {
                let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
                if !name.isEmpty { visit.name = name }
            }
        }
        .confirmationDialog("Apagar este espaço?", isPresented: $confirmsDelete, titleVisibility: .visible) {
            Button("Apagar \(visit.name)", role: .destructive) {
                isDeleted = true
                dismiss()
                store.delete(visit.id)
            }
        } message: {
            Text("A planta, o modelo 3D, as fotos, os vídeos e as notas serão perdidos.")
        }
        .onChange(of: visit) { _, updated in
            if !isDeleted { store.save(updated) }
        }
        .task(id: toast) {
            guard toast != nil else { return }
            try? await Task.sleep(for: .seconds(3.5))
            if !Task.isCancelled { toast = nil }
        }
    }

    // MARK: - Tela principal

    private var main: some View {
        VStack(spacing: 0) {
            bar
            if showsData {
                DataView(
                    visit: $visit,
                    onRoom: { sheet = .room($0) },
                    onAddMedia: { sheet = .media }
                )
            } else {
                stage
            }
        }
        .background(background.ignoresSafeArea())
        .overlay(alignment: .bottom) {
            if let toast {
                Toast(text: toast).padding(.bottom, 92).transition(.opacity)
            }
        }
    }

    private var background: Color {
        if showsData { return Theme.paper }
        return mode == .model ? Color(hex: palette.background3D) : palette.background
    }

    private var bar: some View {
        HStack(spacing: 10) {
            RoundButton(icon: "chevron.left", label: showsData ? "Voltar à planta" : "Voltar") {
                if showsData { showsData = false } else { dismiss() }
            }
            VStack(spacing: 1) {
                Text(title).font(.system(size: 18, weight: .bold)).lineLimit(1)
                Text(subtitle).font(.system(size: 13)).foregroundStyle(Theme.muted).lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .combine)
            shareMenu
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
    }

    private var title: String {
        guard showsData else { return visit.name }
        return visit.isSingleRoom ? "Dados do cômodo" : "Dados do imóvel"
    }

    private var subtitle: String {
        if showsData { return visit.name }
        var text = Format.area(visit.plan.totalArea)
        if visit.plan.rooms.count > 1 { text += ", \(visit.plan.rooms.count) cômodos" }
        return text
    }

    private var shareMenu: some View {
        Menu {
            Button("Enviar planta em PDF", systemImage: "doc") {
                share { try PlanExporter.pdf(visit, layers: preferences.layers) }
            }
            Button("Enviar planta como imagem", systemImage: "photo") {
                share { try PlanExporter.png(visit, story: story, layers: preferences.layers) }
            }
            if let model = store.modelURL(for: visit.id) {
                Button("Ver escaneamento em 3D", systemImage: "arkit") { previewURL = model }
                Button("Enviar modelo 3D", systemImage: "cube") { sharedFile = SharedFile(url: model) }
            }
            Divider()
            Button("Mudar o nome", systemImage: "pencil") {
                newName = visit.name
                isRenaming = true
            }
            Button("Apagar", systemImage: "trash", role: .destructive) { confirmsDelete = true }
        } label: {
            RoundIcon(icon: "square.and.arrow.up")
        }
        .accessibilityLabel("Compartilhar e mais opções")
    }

    // MARK: - Planta e 3D

    private var stage: some View {
        ZStack {
            drawing
                .ignoresSafeArea(.all, edges: .bottom)
                .onTapGestureIf(showsLayers) { showsLayers = false }
            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    modePicker
                    Spacer()
                    RoundButton(icon: "square.3.layers.3d", label: "O que mostrar", isOn: showsLayers) {
                        withAnimation(.easeOut(duration: 0.18)) { showsLayers.toggle() }
                    }
                    RoundButton(icon: "viewfinder", label: "Centralizar") { center() }
                }
                HStack(alignment: .top) {
                    if visit.plan.stories.count > 1 { storyMenu }
                    Spacer()
                    if showsLayers {
                        layersPanel.transition(.scale(scale: 0.92, anchor: .topTrailing).combined(with: .opacity))
                    }
                }
                Spacer()
                dock
            }
            .padding(.horizontal, 14)
            .padding(.top, 8)
            .padding(.bottom, 8)
        }
    }

    @ViewBuilder
    private var drawing: some View {
        if mode == .model {
            PlanModelView(
                content: ModelContent(plan: plan, layers: preferences.layers, palette: palette),
                centerRequest: centerRequest,
                onRoom: { sheet = .room($0) }
            )
        } else {
            let plan = self.plan
            let bounds = PlanBounds(plan.allPoints)
            let insets = EdgeInsets(top: 84, leading: 34, bottom: 132, trailing: 34)
            let photos = Dictionary(grouping: visit.allMedia.filter { $0.roomID != nil }, by: { $0.roomID ?? UUID() })
                .mapValues { $0.count }
            PlanStage(
                viewport: $viewport,
                bounds: bounds,
                insets: insets,
                canvas: { viewport in
                    PlanCanvas(
                        plan: plan, layers: preferences.layers, palette: palette, insets: insets,
                        zoom: viewport.zoom, pan: viewport.pan, bounds: bounds, photoCounts: photos
                    )
                },
                onTap: { point, map in tap(point, map) }
            )
            .accessibilityLabel("Planta. Toque em um cômodo ou em uma parede para abrir.")
        }
    }

    private func tap(_ point: CGPoint, _ map: PlanMapping) {
        let place = map.plan(point)
        let tolerance = Double(14 / map.scale)
        if let wall = Planner.nearestWall(to: place, in: plan.walls, tolerance: tolerance) {
            sheet = .wall(wall)
        } else if let room = plan.rooms.first(where: { room in
            room.outlines.contains { Geometry.contains($0, place) }
        }) {
            sheet = .room(room.id)
        }
    }

    private func center() {
        withAnimation(.easeOut(duration: 0.2)) { viewport = Viewport() }
        centerRequest += 1
    }

    private var modePicker: some View {
        HStack(spacing: 0) {
            modeButton("Planta", .plan)
            modeButton("3D", .model)
        }
        .padding(4)
        .glass(24)
    }

    private func modeButton(_ title: String, _ value: PlanMode) -> some View {
        Button {
            withAnimation(.spring(duration: 0.3)) { mode = value }
        } label: {
            Text(title)
                .font(.system(size: 15, weight: mode == value ? .semibold : .regular))
                .foregroundStyle(mode == value ? Theme.onTape : Theme.ink)
                .frame(width: 82, height: 36)
                .background(mode == value ? Theme.tape : Color.clear, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(mode == value ? .isSelected : [])
    }

    private var storyMenu: some View {
        Menu {
            ForEach(visit.plan.stories, id: \.self) { value in
                Button("Andar \(value)") {
                    story = value
                    center()
                }
            }
        } label: {
            Label("Andar \(story)", systemImage: "building.2")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Theme.ink)
                .padding(.horizontal, 14)
                .frame(height: 40)
                .glass(20)
        }
    }

    private var layersPanel: some View {
        VStack(spacing: 0) {
            LayerToggles(layers: $preferences.layers, isCompact: true)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .frame(width: 212)
        .glass(22)
    }

    private var dock: some View {
        HStack(spacing: 4) {
            DockButton(title: "Foto", icon: "camera") { sheet = .media }
            DockButton(title: "Dados", icon: "chart.bar") {
                showsLayers = false
                showsData = true
            }
            DockButton(title: "Planejar", icon: "square.split.bottomrightquarter", isMain: true) {
                showsLayers = false
                isPlanning = true
            }
        }
        .padding(6)
        .glass(26)
    }

    // MARK: - Folhas

    @ViewBuilder
    private func content(of sheet: Sheet) -> some View {
        switch sheet {
        case .room(let id):
            RoomSheet(visit: $visit, roomID: id)
        case .wall(let wall):
            WallMeasureSheet(visit: $visit, wall: wall)
        case .media:
            AddMediaSheet(visit: $visit) { toast = $0 }
        }
    }

    private func share(_ makeFile: () throws -> URL) {
        do {
            sharedFile = SharedFile(url: try makeFile())
        } catch {
            toast = "Não foi possível exportar: \(error.localizedDescription)"
        }
    }
}

private extension View {
    /// Enquanto o painel está aberto, um toque fora só fecha o painel.
    @ViewBuilder
    func onTapGestureIf(_ active: Bool, perform action: @escaping () -> Void) -> some View {
        overlay {
            if active {
                Color.clear.contentShape(Rectangle()).onTapGesture(perform: action)
            }
        }
    }
}

struct DockButton: View {
    let title: String
    let icon: String
    var isMain = false
    var isOn = false
    let action: () -> Void

    private var color: Color {
        if isMain { return Theme.onTape }
        return Theme.ink
    }

    private var fill: Color {
        if isMain { return Theme.tape }
        return isOn ? Theme.soft : Color.clear
    }

    var body: some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: icon).font(.system(size: 19, weight: .medium)).frame(height: 22)
                Text(title).font(.system(size: 12, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .foregroundStyle(color)
            .frame(maxWidth: .infinity, minHeight: 54)
            .background(fill, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .buttonStyle(PressStyle())
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

struct LayerToggles: View {
    @Binding var layers: PlanLayers
    var isCompact = false

    var body: some View {
        Group {
            row("Móveis", $layers.furniture)
            row("Louças", $layers.fixtures)
            row("Medidas", $layers.measures)
            row(isCompact ? "Nomes" : "Nomes dos cômodos", $layers.names)
            row(isCompact ? "Fotos" : "Quantidade de fotos", $layers.media)
        }
        .tint(Theme.teal)
    }

    private func row(_ title: String, _ value: Binding<Bool>) -> some View {
        Toggle(title, isOn: value).frame(minHeight: isCompact ? 44 : 52)
    }
}
