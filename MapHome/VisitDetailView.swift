import QuickLook
import SwiftUI

private struct SharedFile: Identifiable {
    let url: URL
    var id: URL { url }
}

struct VisitDetailView: View {
    @EnvironmentObject private var store: VisitStore
    @State private var visit: Visit
    @State private var layers = PlanLayers()
    @State private var story: Int
    @State private var sharedFile: SharedFile?
    @State private var previewURL: URL?

    init(visit: Visit) {
        _visit = State(initialValue: visit)
        _story = State(initialValue: visit.plan.stories.first ?? 0)
    }

    private var plan: FloorPlan { visit.plan.filtered(story: story) }

    var body: some View {
        List {
            Section {
                if visit.plan.stories.count > 1 {
                    Picker("Andar", selection: $story) {
                        ForEach(visit.plan.stories, id: \.self) { Text("Andar \($0)").tag($0) }
                    }
                    .pickerStyle(.segmented)
                }
                InteractivePlan(plan: plan, layers: layers)
                    .frame(height: 420)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .listRowInsets(EdgeInsets())
            } footer: {
                Text("Pinça para ampliar, arraste para mover, dois toques para centralizar.")
            }

            Section("O que mostrar") {
                Toggle("Móveis e eletrodomésticos", isOn: $layers.furniture)
                Toggle("Louças, escada e lareira", isOn: $layers.fixtures)
                Toggle("Medidas das paredes", isOn: $layers.measures)
                Toggle("Nomes dos cômodos", isOn: $layers.names)
            }

            Section {
                ForEach($visit.plan.rooms) { $room in
                    if room.story == story {
                        VStack(alignment: .leading) {
                            TextField("Nome do cômodo", text: $room.name)
                            Text(measures(of: room))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            } header: {
                Text("Cômodos")
            } footer: {
                if plan.totalArea > 0 {
                    Text("Área interna: \(Format.area(plan.totalArea))")
                }
            }

            if !plan.items.isEmpty {
                Section("Itens encontrados") {
                    ForEach(plan.items) { item in
                        LabeledContent(item.name) {
                            Text("\(Format.meters(item.width)) × \(Format.meters(item.depth))")
                        }
                    }
                }
            }

            Section("Anotações") {
                TextField("Preço, condomínio, sol, barulho…", text: $visit.notes, axis: .vertical)
                    .lineLimit(4...)
            }
        }
        .navigationTitle(visit.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Menu {
                Button("PDF da planta") { share { try PlanExporter.pdf(visit, layers: layers) } }
                Button("Imagem da planta") { share { try PlanExporter.png(visit, story: story, layers: layers) } }
                if let model = store.modelURL(for: visit.id) {
                    Button("Ver em 3D") { previewURL = model }
                    Button("Enviar modelo 3D") { sharedFile = SharedFile(url: model) }
                }
            } label: {
                Image(systemName: "square.and.arrow.up")
            }
        }
        .sheet(item: $sharedFile) { ShareSheet(url: $0.url) }
        .quickLookPreview($previewURL)
        .onChange(of: visit) { _, updated in store.save(updated) }
    }

    private func measures(of room: PlanRoom) -> String {
        var parts: [String] = []
        if let area = room.area { parts.append(Format.area(area)) }
        if let height = room.ceilingHeight { parts.append("pé-direito \(Format.meters(height))") }
        return parts.isEmpty ? "Sem medidas" : parts.joined(separator: " · ")
    }

    private func share(_ makeFile: () throws -> URL) {
        do {
            sharedFile = SharedFile(url: try makeFile())
        } catch {
            store.errorMessage = "Não foi possível exportar: \(error.localizedDescription)"
        }
    }
}
