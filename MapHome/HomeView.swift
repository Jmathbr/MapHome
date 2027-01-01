import RoomPlan
import SwiftUI

struct HomeView: View {
    private enum Filter: Hashable { case all, full, room }

    @EnvironmentObject private var store: VisitStore
    @EnvironmentObject private var preferences: Preferences
    let onOpen: (UUID) -> Void
    @State private var filter: Filter = .all
    @State private var deleting: Visit?

    private var visits: [Visit] {
        store.visits.filter { visit in
            switch filter {
            case .all: return true
            case .full: return !visit.isSingleRoom
            case .room: return visit.isSingleRoom
            }
        }
    }

    private var summary: String {
        let rooms = store.visits.filter { $0.isSingleRoom }.count
        let full = store.visits.count - rooms
        return Format.count(full, "imóvel", "imóveis") + " e "
            + Format.count(rooms, "cômodo avulso", "cômodos avulsos")
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Meus espaços").font(.system(size: 34, weight: .bold)).tracking(-1)
                        .accessibilityAddTraits(.isHeader)
                    Text(summary).font(.system(size: 15)).foregroundStyle(Theme.muted)
                }
                SlidingPicker(
                    options: [(.all, "Todos"), (.full, "Imóveis"), (.room, "Cômodos")],
                    selection: $filter
                )
                if visits.isEmpty {
                    empty
                } else if preferences.layout == .list {
                    list
                } else {
                    cards
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 20)
            .padding(.bottom, 110)
        }
        .confirmationDialog(
            "Apagar este espaço?",
            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
            titleVisibility: .visible,
            presenting: deleting
        ) { visit in
            Button("Apagar \(visit.name)", role: .destructive) { store.delete(visit.id) }
        } message: { _ in
            Text("A planta, o modelo 3D, as fotos, os vídeos e as notas serão perdidos.")
        }
    }

    private var empty: some View {
        ContentUnavailableView(
            "Nada por aqui ainda",
            systemImage: "house",
            description: Text(RoomCaptureSession.isSupported
                              ? "Toque em Escanear para começar."
                              : "Este aparelho não tem o sensor LiDAR necessário.")
        )
        .padding(.top, 60)
    }

    private var list: some View {
        LazyVStack(spacing: 10) {
            ForEach(visits) { visit in open(visit) { SpaceRow(visit: visit) } }
        }
    }

    /// O cartão grande é sempre o último alterado.
    private var cards: some View {
        VStack(spacing: 12) {
            if let first = visits.first { open(first) { HeroCard(visit: first) } }
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible())], spacing: 12) {
                ForEach(visits.dropFirst()) { visit in open(visit) { SpaceCard(visit: visit) } }
            }
        }
    }

    private func open<Content: View>(_ visit: Visit, @ViewBuilder content: () -> Content) -> some View {
        Button { onOpen(visit.id) } label: { content() }
            .buttonStyle(PressStyle())
            .contextMenu {
                Button("Apagar", systemImage: "trash", role: .destructive) { deleting = visit }
            }
    }
}

private extension Visit {
    var kindLine: String {
        let what = isSingleRoom ? "Só um cômodo" : Format.count(plan.rooms.count, "cômodo", "cômodos")
        let day = date.formatted(
            .dateTime.day().month(.abbreviated).locale(Locale(identifier: "pt_BR"))
        )
        return "\(what), \(day)"
    }

    var mediaLine: String {
        allMedia.isEmpty ? "Sem fotos ou vídeos" : MediaItem.summary(allMedia)
    }
}

/// Selos discretos: planejamento e quantidade de arquivos.
private struct SpaceMarks: View {
    let visit: Visit
    var isHero = false

    var body: some View {
        HStack(spacing: isHero ? 6 : 4) {
            if visit.project != nil {
                mark { Image(systemName: "square.split.bottomrightquarter") }
                    .accessibilityLabel("Tem planejamento")
            }
            if visit.allMedia.isEmpty {
                ZStack {
                    Image(systemName: "camera")
                    Rectangle().frame(width: 17, height: 1.5).rotationEffect(.degrees(45))
                }
                .font(.system(size: isHero ? 13 : 11))
                .foregroundStyle(isHero ? Color.white.opacity(0.7) : Theme.muted)
                .padding(.horizontal, 4)
                .accessibilityHidden(true)
            } else {
                mark {
                    HStack(spacing: 3) {
                        Image(systemName: visit.allMedia.allSatisfy { $0.isVideo } ? "video" : "camera")
                        Text("\(visit.allMedia.count)").font(Theme.number(isHero ? 13 : 12))
                    }
                }
                .accessibilityHidden(true)
            }
        }
    }

    private func mark<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        content()
            .font(.system(size: isHero ? 12 : 10, weight: .semibold))
            .foregroundStyle(isHero ? Color.white.opacity(0.9) : Theme.ink)
            .padding(.horizontal, isHero ? 8 : 6)
            .frame(height: isHero ? 24 : 20)
            .background(isHero ? Color.white.opacity(0.12) : Theme.soft, in: Capsule())
    }
}

private struct AreaText: View {
    let visit: Visit
    let size: CGFloat

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(Format.number(visit.plan.totalArea, 1)).font(Theme.number(size))
            Text("m²").font(Theme.number(size * 0.58))
        }
        .lineLimit(1)
        .fixedSize()
    }
}

private struct SpaceRow: View {
    let visit: Visit

    var body: some View {
        HStack(spacing: 14) {
            PlanThumbnail(plan: visit.plan)
                .frame(width: 92, height: 72)
                .background(Theme.soft, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(visit.name).font(.system(size: 16, weight: .semibold)).lineLimit(2).multilineTextAlignment(.leading)
                Text(visit.kindLine).font(.system(size: 13)).foregroundStyle(Theme.muted).lineLimit(1)
                Text(visit.mediaLine).font(.system(size: 13)).foregroundStyle(Theme.muted).lineLimit(1)
            }
            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: 6) {
                AreaText(visit: visit, size: 24)
                SpaceMarks(visit: visit)
            }
        }
        .foregroundStyle(Theme.ink)
        .padding(.leading, 10)
        .padding(.trailing, 16)
        .padding(.vertical, 10)
        .frame(minHeight: 100)
        .cardSurface(22)
    }
}

private struct SpaceCard: View {
    let visit: Visit

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            PlanThumbnail(plan: visit.plan)
                .frame(height: 118)
                .frame(maxWidth: .infinity)
                .background(Theme.soft)
            VStack(alignment: .leading, spacing: 2) {
                Text(visit.name)
                    .font(.system(size: 16, weight: .semibold))
                    .lineLimit(2, reservesSpace: true)
                    .multilineTextAlignment(.leading)
                Text(visit.kindLine).font(.system(size: 13)).foregroundStyle(Theme.muted).lineLimit(1)
                Text(visit.mediaLine).font(.system(size: 13)).foregroundStyle(Theme.muted).lineLimit(1)
                HStack {
                    AreaText(visit: visit, size: 24)
                    Spacer(minLength: 4)
                    SpaceMarks(visit: visit)
                }
                .padding(.top, 6)
            }
            .padding(.horizontal, 14)
            .padding(.top, 10)
            .padding(.bottom, 14)
        }
        .foregroundStyle(Theme.ink)
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .cardSurface(24)
    }
}

private struct HeroCard: View {
    let visit: Visit

    var body: some View {
        VStack(spacing: 0) {
            PlanThumbnail(plan: visit.plan, isHero: true).frame(height: 206)
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(visit.name).font(.system(size: 21, weight: .bold)).lineLimit(2).multilineTextAlignment(.leading)
                    Text(visit.kindLine).font(.system(size: 13)).opacity(0.8)
                    Text(visit.mediaLine).font(.system(size: 13)).opacity(0.8)
                }
                Spacer()
                AreaText(visit: visit, size: 40).foregroundStyle(Theme.tape)
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 18)
            TapeStrip()
        }
        .foregroundStyle(.white)
        .background(Theme.hero)
        .overlay(alignment: .topTrailing) { SpaceMarks(visit: visit, isHero: true).padding(14) }
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
    }
}

// MARK: - Novo escaneamento

struct NewScanSheet: View {
    @Environment(\.dismiss) private var dismiss
    let onStart: (Visit) -> Void
    @State private var kind: Visit.Kind = .full
    @State private var name = ""
    private let isSupported = RoomCaptureSession.isSupported

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                SheetTitle(title: "O que você vai escanear?")
                HStack(alignment: .top, spacing: 10) {
                    option(.full, "Imóvel completo", "Um cômodo por vez, tudo em uma planta.", icon: "house")
                    option(.room, "Só um cômodo", "Rápido, para medir um quarto, por exemplo.", icon: "door.left.hand.open")
                }
                Text("Nome").padding(.top, 4)
                TextField(kind == .full ? "Endereço ou apelido" : "Ex.: Quarto da visita", text: $name)
                    .submitLabel(.done)
                    .padding(14)
                    .cardSurface(18)
                if kind == .room {
                    ChipFlow() {
                        ForEach(["Quarto", "Sala", "Cozinha", "Banheiro"], id: \.self) { title in
                            Chip(title: title) { name = title }
                        }
                    }
                }
                if !isSupported {
                    Text("Este aparelho não tem o sensor LiDAR necessário.")
                        .font(.system(size: 14))
                        .foregroundStyle(Theme.error)
                }
                Button("Começar") { start() }
                    .buttonStyle(MainButtonStyle())
                    .disabled(!isSupported)
                Button("Cancelar") { dismiss() }.buttonStyle(PlainWideStyle())
            }
            .padding(20)
            .padding(.top, 12)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private func option(_ value: Visit.Kind, _ title: String, _ text: String, icon: String) -> some View {
        let isOn = kind == value
        return Button { kind = value } label: {
            VStack(alignment: .leading, spacing: 4) {
                Image(systemName: icon).font(.system(size: 28)).frame(height: 40)
                Text(title).font(.system(size: 16, weight: .semibold))
                Text(text).font(.system(size: 13)).foregroundStyle(Theme.muted).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .foregroundStyle(Theme.ink)
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 140, alignment: .topLeading)
            .background(isOn ? Theme.tape.opacity(0.18) : Color.clear)
            .cardSurface(22)
            .overlay {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .strokeBorder(isOn ? Theme.ink : Color.clear, lineWidth: 2)
            }
        }
        .buttonStyle(PressStyle())
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private func start() {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let fallback = kind == .full ? "Imóvel sem nome" : "Cômodo sem nome"
        onStart(Visit(name: clean.isEmpty ? fallback : clean, kind: kind))
        dismiss()
    }
}
