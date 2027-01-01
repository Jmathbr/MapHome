import SwiftUI

/// Planejamento em tela cheia, com os botões por cima da planta.
struct PlannerView: View {
    private enum Sheet: Identifiable {
        case catalog
        case list
        case size(UUID)

        var id: String {
            switch self {
            case .catalog: return "catalog"
            case .list: return "list"
            case .size(let id): return "size-\(id)"
            }
        }
    }

    @Binding var visit: Visit
    let onClose: () -> Void

    @Environment(\.colorScheme) private var scheme
    @StateObject private var planner: Planner
    @State private var mode: PlanMode = .plan
    @State private var viewport = Viewport()
    @State private var centerRequest = 0
    @State private var canvasSize = CGSize.zero
    @State private var sheet: Sheet?
    @State private var toast: String?
    @FocusState private var editsName: Bool

    private let insets = EdgeInsets(top: 150, leading: 34, bottom: 96, trailing: 34)
    private let layers = PlanLayers()

    init(visit: Binding<Visit>, story: Int, onClose: @escaping () -> Void) {
        _visit = visit
        self.onClose = onClose
        let value = visit.wrappedValue
        _planner = StateObject(wrappedValue: Planner(plan: value.plan, project: value.project, story: story))
    }

    private var palette: PlanPalette { .screen(scheme) }
    private var bounds: PlanBounds? { PlanBounds(planner.current.structurePoints) }
    private var isComparing: Bool { planner.comparison != nil }

    var body: some View {
        ZStack {
            drawing.ignoresSafeArea(.all, edges: .bottom)
            VStack(spacing: 8) {
                topBar
                if isComparing { comparisonPicker } else { addBar }
                if let toast { Toast(text: toast).padding(.horizontal, -24) }
                Spacer()
                bottomPanel
            }
            .padding(.horizontal, 14)
            .padding(.top, 6)
            .padding(.bottom, 8)
        }
        .background((mode == .model ? Color(hex: palette.background3D) : palette.background).ignoresSafeArea())
        .selectsTextOnFocus()
        .sheet(item: $sheet) { sheet in
            content(of: sheet).sheetStyle()
        }
        .onChange(of: planner.revision) { _, _ in visit.project = planner.result }
        .task(id: toast) {
            guard toast != nil else { return }
            try? await Task.sleep(for: .seconds(4.5))
            if !Task.isCancelled { toast = nil }
        }
    }

    // MARK: - Desenho

    /// O que aparece agora: o planejado ou, na comparação, o atual.
    private var shown: FloorPlan {
        guard planner.comparison == .current else { return planner.planned }
        return planner.current
    }

    private var shownChanges: WallChanges? {
        planner.comparison == .changes ? planner.changes : nil
    }

    @ViewBuilder
    private var drawing: some View {
        if mode == .model {
            PlanModelView(
                content: ModelContent(
                    plan: shown, currentPlan: planner.current, layers: layers,
                    showsEveryItem: true, changes: shownChanges, palette: palette
                ),
                centerRequest: centerRequest,
                onRoom: nil
            )
        } else {
            let plan = shown
            let changes = shownChanges
            let selection = planner.selection
            let hasClash = planner.selectedItem.map { planner.clash(of: $0) != nil } ?? false
            PlanStage(
                viewport: $viewport,
                bounds: bounds,
                insets: insets,
                canvas: { viewport in
                    PlanCanvas(
                        plan: plan, layers: layers, palette: palette, insets: insets,
                        zoom: viewport.zoom, pan: viewport.pan, bounds: bounds,
                        isPlanning: true, changes: changes, selection: selection, selectionHasClash: hasClash
                    )
                },
                onTap: { point, map in tap(point, map) },
                onGrab: { point, map in grab(point, map) },
                onMove: { move, map in
                    planner.drag(by: PlanPoint(x: Double(move.width / map.scale), y: Double(move.height / map.scale)))
                },
                onDrop: { planner.endDrag() }
            )
            .background {
                GeometryReader { proxy in
                    Color.clear
                        .onAppear { canvasSize = proxy.size }
                        .onChange(of: proxy.size) { _, size in canvasSize = size }
                }
            }
        }
    }

    private func tap(_ point: CGPoint, _ map: PlanMapping) {
        editsName = false
        guard !isComparing else { return }
        planner.selection = planner.hit(map.plan(point), tolerance: Double(16 / map.scale))
    }

    private func grab(_ point: CGPoint, _ map: PlanMapping) -> Bool {
        editsName = false
        var corner: Int?
        if let item = planner.selectedItem {
            let handles = SelectionHandles.points(of: item, map: map)
            let distances = handles.map { hypot($0.x - point.x, $0.y - point.y) }
            if let nearest = distances.min(), nearest < 22 { corner = distances.firstIndex(of: nearest) }
        }
        return planner.startDrag(at: map.plan(point), corner: corner, tolerance: Double(16 / map.scale))
    }

    /// Meio da parte visível da tela, em metros.
    private var visibleCenter: PlanPoint {
        let map = PlanMapping(
            bounds: bounds, size: canvasSize, insets: insets, zoom: viewport.zoom, pan: viewport.pan
        )
        let middle = CGPoint(
            x: canvasSize.width / 2,
            y: (canvasSize.height + insets.top - insets.bottom) / 2
        )
        return map?.plan(middle) ?? bounds?.center ?? PlanPoint(x: 0, y: 0)
    }

    private func center() {
        withAnimation(.easeOut(duration: 0.2)) { viewport = Viewport() }
        centerRequest += 1
    }

    // MARK: - Topo

    private var topBar: some View {
        HStack(spacing: 6) {
            RoundButton(icon: "chevron.left", label: isComparing ? "Voltar a editar" : "Sair do planejamento") {
                if isComparing { planner.comparison = nil } else { onClose() }
            }
            Spacer(minLength: 0)
            Button {
                editsName = false
                planner.comparison = isComparing ? nil : .changes
            } label: {
                Text("Comparar")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(isComparing ? Theme.onTape : .white)
                    .padding(.horizontal, 14)
                    .frame(height: 44)
                    .background(isComparing ? Theme.tape : Theme.teal, in: Capsule())
            }
            .buttonStyle(PressStyle())
            .accessibilityAddTraits(isComparing ? .isSelected : [])
            RoundButton(icon: "list.bullet", label: "Lista de móveis e mais opções") { sheet = .list }
                .disabled(isComparing)
            RoundButton(icon: "arrow.uturn.backward", label: "Desfazer") { planner.undo() }
                .disabled(isComparing || planner.history.isEmpty)
            RoundButton(
                icon: mode == .plan ? "cube" : "map",
                label: mode == .plan ? "Ver em 3D" : "Ver a planta"
            ) {
                editsName = false
                mode = mode == .plan ? .model : .plan
            }
            RoundButton(icon: "viewfinder", label: "Centralizar") { center() }
        }
    }

    private var addBar: some View {
        HStack(spacing: 2) {
            addButton("Retângulo", icon: "rectangle") { add(.rectangle) }
            addButton("Círculo", icon: "circle") { add(.circle) }
            addButton("Modelo", icon: "sofa") { sheet = .catalog }
            addButton("Parede", icon: "ruler") {
                mode = .plan
                planner.addWall(around: visibleCenter)
            }
        }
        .padding(5)
        .glass(22)
    }

    private func addButton(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: icon).font(.system(size: 18, weight: .medium)).frame(height: 21)
                Text(title).font(.system(size: 12, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .foregroundStyle(Theme.ink)
            .frame(maxWidth: .infinity, minHeight: 50)
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel("Adicionar \(title.lowercased())")
    }

    private func add(_ model: CatalogItem) {
        mode = .plan
        planner.add(model, around: visibleCenter, prefersFreeSpot: viewport.zoom <= 1)
        // Dá tempo de o painel aparecer antes de abrir o teclado.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { editsName = true }
    }

    private var comparisonPicker: some View {
        SlidingPicker(
            options: [(.current, "Atual"), (.planned, "Planejado"), (.changes, "Mudanças")],
            selection: Binding<Planner.Comparison>(
                get: { planner.comparison ?? .changes },
                set: { planner.comparison = $0 }
            )
        )
        .glass(18)
    }

    // MARK: - Painel de baixo

    @ViewBuilder
    private var bottomPanel: some View {
        if planner.comparison == .changes {
            legend
        } else if isComparing {
            EmptyView()
        } else if mode == .model {
            hint("Arraste para girar")
        } else if let item = planner.selectedItem {
            itemPanel(item)
        } else if let wall = planner.selectedWall {
            wallPanel(wall)
        } else if planner.planned.items.isEmpty {
            hint("Toque em Retângulo para colocar um móvel")
        }
    }

    private func hint(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 14))
            .foregroundStyle(Theme.card)
            .padding(.horizontal, 16)
            .padding(.vertical, 9)
            .background(Theme.ink.opacity(0.9), in: Capsule())
            .allowsHitTesting(false)
    }

    private func itemPanel(_ item: PlanItem) -> some View {
        VStack(spacing: 8) {
            HStack(spacing: 10) {
                ItemNameField(name: item.name) { planner.rename(item.id, to: $0) }
                    .id(item.id)
                    .focused($editsName)
                Text(Planner.size(width: item.width, depth: item.depth, isRound: item.isRound))
                    .font(Theme.number(16))
                    .lineLimit(1)
                    .fixedSize()
            }
            if let clash = planner.clash(of: item) {
                Text(clash)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.error)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            actions(canRotate: !item.isRound, id: item.id)
        }
        .padding(12)
        .glass(26)
    }

    private func wallPanel(_ wall: PlanSegment) -> some View {
        VStack(spacing: 8) {
            HStack {
                Text("Parede").fontWeight(.semibold)
                Spacer()
                Text(Format.meters(wall.measure)).font(Theme.number(16))
            }
            .padding(.horizontal, 4)
            actions(canRotate: true, id: wall.id)
        }
        .padding(12)
        .glass(26)
    }

    private func actions(canRotate: Bool, id: UUID) -> some View {
        HStack(spacing: 8) {
            if canRotate { action("Girar") { planner.rotateSelection() } }
            action("Tamanho") {
                editsName = false
                sheet = .size(id)
            }
            action("Retirar") {
                editsName = false
                if planner.removeSelection() {
                    toast = "Só um teste no papel. O app não sabe se a parede é estrutural: confirme com um engenheiro."
                }
            }
            action("Pronto", isMain: true) {
                editsName = false
                planner.selection = nil
            }
        }
    }

    private func action(_ title: String, isMain: Bool = false, perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            Text(title)
                .font(.system(size: 14, weight: .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .foregroundStyle(isMain ? Theme.onTape : Theme.ink)
                .frame(maxWidth: .infinity, minHeight: 46)
                .background(isMain ? Theme.tape : Theme.soft, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(PressStyle())
    }

    private var legend: some View {
        let changes = planner.changes
        return VStack(alignment: .leading, spacing: 8) {
            if !changes.gone.isEmpty {
                legendRow(changes.gone.count > 1 ? "Paredes que saem" : "Parede que sai", changes.gone, Theme.gone)
            }
            if !changes.new.isEmpty {
                legendRow(changes.new.count > 1 ? "Paredes que entram" : "Parede que entra", changes.new, Theme.new)
            }
            Text(changes.isEmpty
                 ? "Nenhuma parede mudou ainda. Volte, toque em uma parede e escolha Retirar."
                 : "Mudança estrutural: antes de obra, confirme com um engenheiro.")
                .font(.system(size: 13))
                .foregroundStyle(Theme.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .glass(26)
    }

    private func legendRow(_ title: String, _ walls: [PlanSegment], _ color: Color) -> some View {
        HStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 3).fill(color).frame(width: 24, height: 7)
            Text(title).font(.system(size: 15))
            Spacer()
            Text(walls.map { Format.meters($0.measure) }.joined(separator: ", "))
                .font(Theme.number(15))
                .multilineTextAlignment(.trailing)
        }
    }

    // MARK: - Folhas

    @ViewBuilder
    private func content(of sheet: Sheet) -> some View {
        switch sheet {
        case .catalog:
            CatalogSheet { add($0) }
        case .list:
            PlannerList(planner: planner) { mode = .plan }
        case .size(let id):
            sizeSheet(id)
        }
    }

    @ViewBuilder
    private func sizeSheet(_ id: UUID) -> some View {
        if let item = planner.project.items.first(where: { $0.id == id }) {
            MeasureSheet(
                title: item.name, text: "O escaneamento não muda.", fields: sizeFields(of: item),
                onSave: { values in
                    let width = values["width"] ?? item.width
                    planner.resizeItem(
                        id, width: width,
                        depth: item.isRound ? width : values["depth"] ?? item.depth,
                        height: values["height"] ?? item.height
                    )
                }
            )
        } else if let wall = planner.project.walls.first(where: { $0.id == id }) {
            MeasureSheet(
                title: "Parede", text: "O escaneamento não muda.",
                fields: [MeasureField(
                    id: "length", title: "Comprimento", detail: "só no planejamento", value: wall.measure
                )],
                onSave: { values in
                    if let length = values["length"] { planner.resizeWall(id, to: length) }
                }
            )
        }
    }

    private func sizeFields(of item: PlanItem) -> [MeasureField] {
        let height = MeasureField(id: "height", title: "Altura", detail: "aparece no 3D", value: item.height)
        if item.isRound {
            return [
                MeasureField(id: "width", title: "Diâmetro", detail: "de uma ponta à outra", value: item.width),
                height,
            ]
        }
        return [
            MeasureField(id: "width", title: "Largura", detail: "↔ na planta", value: item.width),
            MeasureField(id: "depth", title: "Profundidade", detail: "↕ na planta", value: item.depth),
            height,
        ]
    }
}

/// Guarda o que está sendo digitado, para dar para apagar tudo e escrever de novo.
private struct ItemNameField: View {
    let name: String
    let onChange: (String) -> Void
    @State private var text: String

    init(name: String, onChange: @escaping (String) -> Void) {
        self.name = name
        self.onChange = onChange
        _text = State(initialValue: name)
    }

    var body: some View {
        TextField("Nome do móvel", text: $text)
            .font(.system(size: 17, weight: .semibold))
            .submitLabel(.done)
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(Theme.soft, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .onChange(of: text) { _, value in
                if value != name { onChange(value) }
            }
            .onChange(of: name) { _, value in
                // Desfazer muda o nome por fora do campo.
                let typed = text.trimmingCharacters(in: .whitespaces)
                if !typed.isEmpty, typed != value.trimmingCharacters(in: .whitespaces) { text = value }
            }
    }
}

private struct CatalogSheet: View {
    @Environment(\.dismiss) private var dismiss
    let onPick: (CatalogItem) -> Void
    private let columns = [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)]

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                SheetTitle(
                    title: "Móveis com tamanho pronto",
                    text: "São medidas comuns. Depois você ajusta o tamanho."
                )
                LazyVGrid(columns: columns, spacing: 8) {
                    ForEach(CatalogItem.all) { item in
                        Button {
                            dismiss()
                            onPick(item)
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.name).font(.system(size: 15, weight: .semibold))
                                Text(item.size).font(.system(size: 13)).foregroundStyle(Theme.muted)
                            }
                            .foregroundStyle(Theme.ink)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 12)
                            .cardSurface(18)
                        }
                        .buttonStyle(PressStyle())
                    }
                }
                Button("Cancelar") { dismiss() }.buttonStyle(PlainWideStyle())
            }
            .padding(20)
            .padding(.top, 12)
        }
    }
}

private struct PlannerList: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var planner: Planner
    let onSelect: () -> Void

    var body: some View {
        let items = planner.planned.items
        let changes = planner.changes
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                SheetTitle(title: "Meu plano", text: "O escaneamento original não muda.")
                Text("Móveis no plano").font(.system(size: 17, weight: .semibold)).padding(.top, 6)
                if items.isEmpty {
                    Text("A planta começa vazia. Toque em Retângulo para colocar o primeiro móvel.")
                        .font(.system(size: 14))
                        .foregroundStyle(Theme.muted)
                }
                ForEach(items) { item in
                    Button {
                        planner.selection = item.id
                        onSelect()
                        dismiss()
                    } label: {
                        row(item.name, Planner.size(width: item.width, depth: item.depth, isRound: item.isRound))
                    }
                    .buttonStyle(PressStyle())
                }
                if !changes.isEmpty {
                    Text("Paredes").font(.system(size: 17, weight: .semibold)).padding(.top, 6)
                    ForEach(changes.gone.indices, id: \.self) { index in
                        row("Parede de \(Format.meters(changes.gone[index].measure))", "sai")
                    }
                    ForEach(changes.new.indices, id: \.self) { index in
                        row("Parede de \(Format.meters(changes.new[index].measure))", "entra")
                    }
                }
                if !planner.missingItems.isEmpty {
                    Button("Trazer os móveis do escaneamento") {
                        planner.bringScannedItems()
                        dismiss()
                    }
                    .buttonStyle(PlainWideStyle())
                }
                if planner.result != nil {
                    Button("Esvaziar e recomeçar") {
                        planner.restart()
                        dismiss()
                    }
                    .buttonStyle(PlainWideStyle())
                }
                Button("Fechar") { dismiss() }.buttonStyle(PlainWideStyle())
            }
            .padding(20)
            .padding(.top, 12)
        }
    }

    private func row(_ title: String, _ detail: String) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(detail).foregroundStyle(Theme.muted)
        }
        .foregroundStyle(Theme.ink)
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
        .cardSurface(18)
    }
}
