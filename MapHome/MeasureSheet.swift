import SwiftUI
import UIKit

struct MeasureField: Identifiable {
    var id: String
    var title: String
    var detail: String
    var value: Double
}

/// Campos de medida em metros. Só devolve o que foi mudado.
struct MeasureSheet: View {
    @Environment(\.dismiss) private var dismiss
    let title: String
    let text: String
    let fields: [MeasureField]
    var canReset = false
    let onSave: ([String: Double]) -> Void
    var onReset: () -> Void = {}

    @State private var values: [String: String] = [:]
    @FocusState private var focused: String?

    private var invalid: MeasureField? {
        fields.first { Format.parse(typed($0)) == nil }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                SheetTitle(title: title, text: text).padding(.bottom, 6)
                ForEach(fields) { field in row(field) }
                if let invalid {
                    Text("\(invalid.title): digite em metros, por exemplo 2,10.")
                        .font(.system(size: 14))
                        .foregroundStyle(Theme.error)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                Button("Salvar medidas") { save() }
                    .buttonStyle(MainButtonStyle())
                    .disabled(invalid != nil)
                if canReset {
                    Button("Voltar às medidas do LiDAR") {
                        onReset()
                        dismiss()
                    }
                    .buttonStyle(PlainWideStyle())
                }
                Button("Cancelar") { dismiss() }.buttonStyle(PlainWideStyle())
            }
            .padding(20)
            .padding(.top, 12)
        }
        .scrollDismissesKeyboard(.interactively)
        .selectsTextOnFocus()
        .onAppear { focused = fields.first?.id }
    }

    private func row(_ field: MeasureField) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(field.title)
                Text(field.detail).font(.system(size: 13)).foregroundStyle(Theme.muted)
            }
            Spacer()
            TextField("0,00", text: Binding(
                get: { typed(field) },
                set: { values[field.id] = $0 }
            ))
            .keyboardType(.decimalPad)
            .multilineTextAlignment(.trailing)
            .font(Theme.number(25))
            .frame(width: 96)
            .focused($focused, equals: field.id)
            .overlay(alignment: .bottom) { Rectangle().fill(Theme.tape).frame(height: 3).offset(y: 3) }
            .accessibilityLabel(field.title)
            Text("m")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .cardSurface(18)
    }

    private func typed(_ field: MeasureField) -> String {
        values[field.id] ?? Format.number(field.value)
    }

    private func save() {
        var changed: [String: Double] = [:]
        for field in fields where typed(field) != Format.number(field.value) {
            changed[field.id] = Format.parse(typed(field))
        }
        if !changed.isEmpty { onSave(changed) }
        dismiss()
    }
}

extension View {
    /// Ao tocar em um campo, o texto já vem marcado para ser trocado.
    func selectsTextOnFocus() -> some View {
        onReceive(NotificationCenter.default.publisher(for: UITextField.textDidBeginEditingNotification)) { note in
            guard let field = note.object as? UITextField else { return }
            DispatchQueue.main.async { field.selectAll(nil) }
        }
    }
}

// MARK: - Cômodo

struct RoomSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var visit: Visit
    let roomID: UUID
    @State private var editsMeasures = false

    private var index: Int? { visit.plan.rooms.firstIndex { $0.id == roomID } }

    var body: some View {
        ScrollView {
            if let index {
                content(visit.plan.rooms[index], index: index)
                    .padding(20)
                    .padding(.top, 12)
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .sheet(isPresented: $editsMeasures) {
            if let index {
                RoomMeasureSheet(visit: $visit, room: visit.plan.rooms[index]).sheetStyle()
            }
        }
    }

    private func content(_ room: PlanRoom, index: Int) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                TextField("Nome do cômodo", text: $visit.plan.rooms[index].name)
                    .font(.system(size: 27, weight: .bold))
                    .submitLabel(.done)
                Button { dismiss() } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 15, weight: .semibold))
                        .frame(width: 40, height: 40)
                        .background(Theme.card, in: Circle())
                }
                .foregroundStyle(Theme.ink)
                .accessibilityLabel("Fechar")
            }
            HStack {
                measure(room.width, "largura", room.correctedWidth != nil)
                Spacer()
                measure(room.depth, "comprimento", room.correctedDepth != nil)
                Spacer()
                measure(room.height, "altura", room.correctedHeight != nil)
                Spacer()
                VStack(alignment: .leading) {
                    Text(room.measuredArea.map { Format.number($0, 1) } ?? "–").font(Theme.number(20))
                    Text("m²").font(.system(size: 12)).foregroundStyle(Theme.muted)
                }
            }
            .padding(16)
            .cardSurface(18)

            Button("Editar medidas") { editsMeasures = true }
                .fontWeight(.semibold)
                .buttonStyle(PlainWideStyle())

            HStack(alignment: .firstTextBaseline) {
                Text("Fotos e vídeos").font(.system(size: 17, weight: .semibold))
                Spacer()
                Text(MediaItem.summary(visit.media(of: roomID)))
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.muted)
            }
            MediaGrid(visit: $visit, items: visit.media(of: roomID))
            MediaAdder(visitID: visit.id) { added in
                var items = added
                for position in items.indices { items[position].roomID = roomID }
                visit.media = visit.allMedia + items
            }

            Text("Notas").font(.system(size: 17, weight: .semibold))
            NotesField(
                prompt: "O que você quer lembrar deste cômodo?",
                text: Binding(
                    get: { visit.plan.rooms.first { $0.id == roomID }?.notes ?? "" },
                    set: { text in
                        if let index { visit.plan.rooms[index].notes = text.isEmpty ? nil : text }
                    }
                )
            )
        }
    }

    private func measure(_ value: Double?, _ label: String, _ isCorrected: Bool) -> some View {
        VStack(alignment: .leading) {
            MeasureText(value: value, isCorrected: isCorrected).font(Theme.number(20))
            Text(label).font(.system(size: 12)).foregroundStyle(Theme.muted)
        }
    }
}

struct NotesField: View {
    let prompt: String
    @Binding var text: String

    var body: some View {
        TextField(prompt, text: $text, axis: .vertical)
            .lineLimit(4...)
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .cardSurface(18)
    }
}

private struct RoomMeasureSheet: View {
    @Binding var visit: Visit
    let room: PlanRoom

    private var fields: [MeasureField] {
        var result: [MeasureField] = []
        if let value = room.width, let lidar = room.lidarWidth {
            result.append(MeasureField(
                id: RoomMeasure.width.id, title: "Largura",
                detail: "↔ na planta. LiDAR: \(Format.meters(lidar))", value: value
            ))
        }
        if let value = room.depth, let lidar = room.lidarDepth {
            result.append(MeasureField(
                id: RoomMeasure.depth.id, title: "Comprimento",
                detail: "↕ na planta. LiDAR: \(Format.meters(lidar))", value: value
            ))
        }
        if let value = room.height, let lidar = room.ceilingHeight {
            result.append(MeasureField(
                id: RoomMeasure.height.id, title: "Pé-direito",
                detail: "LiDAR: \(Format.meters(lidar))", value: value
            ))
        }
        return result
    }

    var body: some View {
        MeasureSheet(
            title: room.name,
            text: fields.isEmpty
                ? "O LiDAR não conseguiu medir este cômodo."
                : "A área, a planta e o 3D se ajustam à sua medida.",
            fields: fields,
            canReset: room.isCorrected,
            onSave: { values in
                for measure in RoomMeasure.allCases {
                    if let value = values[measure.id] {
                        Corrections.setRoom(room.id, measure, to: value, in: &visit)
                    }
                }
            },
            onReset: {
                for measure in RoomMeasure.allCases {
                    Corrections.setRoom(room.id, measure, to: nil, in: &visit)
                }
            }
        )
    }
}

struct WallMeasureSheet: View {
    @Binding var visit: Visit
    let wall: PlanSegment

    var body: some View {
        MeasureSheet(
            title: "Parede",
            text: Corrections.canReshape(wall)
                ? "O cômodo desta parede, a área e o 3D se ajustam à sua medida."
                : "Esta parede é inclinada: o número muda, mas o desenho continua como o LiDAR mediu.",
            fields: [MeasureField(
                id: "length", title: "Comprimento",
                detail: "LiDAR: \(Format.meters(wall.lidarLength))", value: wall.measure
            )],
            canReset: wall.correctedLength != nil,
            onSave: { values in
                if let value = values["length"] { Corrections.setWall(wall.id, to: value, in: &visit) }
            },
            onReset: { Corrections.setWall(wall.id, to: nil, in: &visit) }
        )
    }
}
