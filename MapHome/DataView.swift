import SwiftUI

/// Tela "Dados": área, cômodos, fotos, itens e notas.
struct DataView: View {
    enum Tab: Hashable { case rooms, media, items, notes }

    enum MediaFilter: Hashable {
        case all
        case general
        case room(UUID)
    }

    @Binding var visit: Visit
    let onRoom: (UUID) -> Void
    let onAddMedia: () -> Void

    @State private var tab: Tab = .rooms
    @State private var filter: MediaFilter = .all

    private var rooms: [PlanRoom] { visit.plan.roomsBySize }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                stats
                SlidingPicker(
                    options: [
                        (.rooms, rooms.count > 1 ? "Cômodos" : "Medidas"),
                        (.media, "Fotos"), (.items, "Itens"), (.notes, "Notas"),
                    ],
                    selection: $tab
                )
                switch tab {
                case .rooms: roomList
                case .media: mediaList
                case .items: itemList
                case .notes: notes
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 40)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Theme.paper)
    }

    // MARK: - Resumo

    private var stats: some View {
        VStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(Format.number(visit.plan.totalArea, 1)).font(Theme.number(50))
                    Text("m²").font(Theme.number(17))
                }
                .foregroundStyle(Theme.tape)
                Text("área interna").font(.system(size: 13)).foregroundStyle(.white.opacity(0.78))
                if rooms.count > 1 {
                    AreaStrip(areas: rooms.map { $0.measuredArea ?? 0 }).padding(.top, 14)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(18)
            .background(Theme.hero, in: RoundedRectangle(cornerRadius: 22, style: .continuous))

            HStack(spacing: 10) {
                if rooms.count == 1, let room = rooms.first {
                    stat(room.width.map { Format.number($0) } ?? "–", "m", "largura")
                    stat(room.depth.map { Format.number($0) } ?? "–", "m", "comprimento")
                } else {
                    stat("\(rooms.count)", nil, "cômodos")
                    stat(rooms.compactMap { $0.height }.max().map { Format.number($0) } ?? "–", "m", "pé-direito")
                }
            }
        }
    }

    private func stat(_ value: String, _ unit: String?, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(value).font(Theme.number(30))
                if let unit { Text(unit).font(Theme.number(15)) }
            }
            Text(label).font(.system(size: 13)).foregroundStyle(Theme.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .cardSurface(22)
    }

    // MARK: - Cômodos

    private var roomList: some View {
        VStack(spacing: 10) {
            ForEach(Array(rooms.enumerated()), id: \.element.id) { position, room in
                Button { onRoom(room.id) } label: {
                    RoomRow(
                        room: room,
                        number: rooms.count > 1 ? position + 1 : nil,
                        media: MediaItem.summary(visit.media(of: room.id))
                    )
                }
                .buttonStyle(PressStyle())
            }
        }
    }

    // MARK: - Fotos

    private var filteredMedia: [MediaItem] {
        switch filter {
        case .all: return visit.allMedia
        case .general: return visit.media(of: nil)
        case .room(let id): return visit.media(of: id)
        }
    }

    private var mediaList: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button(action: onAddMedia) {
                Label("Adicionar fotos ou vídeos", systemImage: "plus")
            }
            .buttonStyle(MainButtonStyle())
            if !visit.isSingleRoom, !visit.allMedia.isEmpty {
                ChipFlow() {
                    chip("Tudo", .all, count: visit.allMedia.count)
                    chip("Geral", .general, count: visit.media(of: nil).count)
                    ForEach(rooms) { room in
                        chip(room.name, .room(room.id), count: visit.media(of: room.id).count)
                    }
                }
            }
            MediaGrid(visit: $visit, items: filteredMedia, showsRoom: !visit.isSingleRoom && filter == .all)
        }
    }

    @ViewBuilder
    private func chip(_ title: String, _ value: MediaFilter, count: Int) -> some View {
        if count > 0 || filter == value {
            Chip(title: "\(title) \(count)", isOn: filter == value) { filter = value }
        }
    }

    // MARK: - Itens e notas

    private var itemList: some View {
        VStack(spacing: 10) {
            if visit.plan.items.isEmpty {
                Text("O escaneamento não encontrou móveis.")
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.muted)
            }
            ForEach(visit.plan.items) { item in
                HStack {
                    Text(item.name)
                    Spacer()
                    Text("\(Format.number(item.width)) × \(Format.meters(item.depth))").foregroundStyle(Theme.muted)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 13)
                .cardSurface(18)
            }
        }
    }

    private var notes: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(visit.isSingleRoom ? "Geral" : "Sobre o imóvel").font(.system(size: 17, weight: .semibold))
            NotesField(prompt: "Preço, condomínio, sol, barulho…", text: $visit.notes)
            let annotated = rooms.filter { !($0.notes ?? "").isEmpty }
            if !annotated.isEmpty {
                Text("Por cômodo").font(.system(size: 17, weight: .semibold)).padding(.top, 6)
                ForEach(annotated) { room in
                    Button { onRoom(room.id) } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(room.name).font(.system(size: 14, weight: .semibold))
                            Text(room.notes ?? "").multilineTextAlignment(.leading)
                        }
                        .foregroundStyle(Theme.ink)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .cardSurface(18)
                    }
                    .buttonStyle(PressStyle())
                }
            }
        }
    }
}

/// Faixa com o tamanho de cada cômodo, numerada como na lista.
private struct AreaStrip: View {
    let areas: [Double]

    var body: some View {
        GeometryReader { proxy in
            let spacing: CGFloat = 3
            let smallest: CGFloat = 20
            let count = CGFloat(areas.count)
            let free = max(proxy.size.width - spacing * (count - 1) - smallest * count, 0)
            let total = max(areas.reduce(0, +), 0.01)
            HStack(spacing: spacing) {
                ForEach(areas.indices, id: \.self) { index in
                    Text("\(index + 1)")
                        .font(Theme.number(15))
                        .minimumScaleFactor(0.6)
                        .lineLimit(1)
                        .foregroundStyle(Theme.onTape)
                        .frame(width: smallest + free * CGFloat(areas[index] / total), height: 28)
                        .background(Theme.tape, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
            }
        }
        .frame(height: 28)
        .clipped()
        .accessibilityHidden(true)
    }
}

private struct RoomRow: View {
    let room: PlanRoom
    let number: Int?
    let media: String

    private var extra: String {
        var parts: [String] = []
        if !media.isEmpty { parts.append(media) }
        if !(room.notes ?? "").isEmpty { parts.append("com notas") }
        return parts.joined(separator: ", ")
    }

    var body: some View {
        HStack(spacing: 12) {
            shape
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline) {
                    Text(room.name).font(.system(size: 17, weight: .semibold)).lineLimit(1)
                    Spacer(minLength: 8)
                    Text(room.measuredArea.map { Format.number($0, 1) } ?? "–").font(Theme.number(23))
                    Text("m²").font(Theme.number(13))
                }
                HStack(spacing: 4) {
                    MeasureText(value: room.width, isCorrected: room.correctedWidth != nil)
                    Text("×")
                    MeasureText(value: room.depth, isCorrected: room.correctedDepth != nil)
                    Text("m, altura")
                    MeasureText(value: room.height, isCorrected: room.correctedHeight != nil)
                    Text("m")
                }
                .font(.system(size: 14))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .foregroundStyle(Theme.muted)
                if !extra.isEmpty {
                    Text(extra).font(.system(size: 14)).foregroundStyle(Theme.muted)
                }
            }
            Image(systemName: "chevron.right").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.muted)
        }
        .foregroundStyle(Theme.ink)
        .padding(12)
        .cardSurface(22)
    }

    private var shape: some View {
        Canvas { context, size in
            let insets = EdgeInsets(top: 10, leading: 10, bottom: 10, trailing: 10)
            guard let map = PlanMapping(bounds: room.bounds, size: size, insets: insets) else { return }
            for outline in room.outlines {
                context.fill(map.polygon(outline), with: .color(Theme.tape.opacity(0.45)))
                context.stroke(map.polygon(outline), with: .color(Theme.ink), lineWidth: 2.5)
            }
        }
        .frame(width: 54, height: 54)
        .background(Theme.soft, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(alignment: .topLeading) {
            if let number {
                Text("\(number)")
                    .font(Theme.number(14))
                    .foregroundStyle(Theme.onTape)
                    .frame(minWidth: 23, minHeight: 23)
                    .background(Theme.tape, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .offset(x: -5, y: -5)
            }
        }
    }
}
