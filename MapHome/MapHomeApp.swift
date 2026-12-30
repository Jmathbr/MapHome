import RoomPlan
import SwiftUI

@main
struct MapHomeApp: App {
    @StateObject private var store = VisitStore()

    var body: some Scene {
        WindowGroup {
            VisitListView().environmentObject(store)
        }
    }
}

struct VisitListView: View {
    @EnvironmentObject private var store: VisitStore
    @State private var askingName = false
    @State private var newName = ""
    @State private var scanning: Visit?
    @State private var deleting: Visit?

    var body: some View {
        NavigationStack {
            List {
                ForEach(store.visits) { visit in
                    NavigationLink(value: visit.id) {
                        VStack(alignment: .leading) {
                            Text(visit.name).font(.headline)
                            Text(subtitle(visit)).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .swipeActions {
                        Button("Apagar") { deleting = visit }.tint(.red)
                    }
                }
            }
            .overlay {
                if store.visits.isEmpty {
                    ContentUnavailableView(
                        "Nenhuma visita",
                        systemImage: "house",
                        description: Text(RoomCaptureSession.isSupported
                                          ? "Toque em + para escanear o primeiro imóvel."
                                          : "Este aparelho não tem o sensor LiDAR necessário.")
                    )
                }
            }
            .navigationTitle("Visitas")
            .navigationDestination(for: UUID.self) { id in
                if let visit = store.visits.first(where: { $0.id == id }) {
                    VisitDetailView(visit: visit)
                }
            }
            .toolbar {
                Button {
                    newName = ""
                    askingName = true
                } label: {
                    Image(systemName: "plus")
                }
                .disabled(!RoomCaptureSession.isSupported)
            }
            .alert("Novo imóvel", isPresented: $askingName) {
                TextField("Endereço ou apelido", text: $newName)
                Button("Cancelar", role: .cancel) {}
                Button("Escanear") {
                    let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
                    scanning = Visit(name: name.isEmpty ? "Imóvel sem nome" : name)
                }
            }
            .confirmationDialog(
                "Apagar esta visita?",
                isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                titleVisibility: .visible,
                presenting: deleting
            ) { visit in
                Button("Apagar \(visit.name)", role: .destructive) { store.delete(visit) }
            } message: { _ in
                Text("A planta, o modelo 3D e as anotações serão perdidos.")
            }
            .fullScreenCover(item: $scanning) { ScanView(visit: $0) }
        }
        .alert(
            "Atenção",
            isPresented: Binding(
                get: { store.errorMessage != nil && scanning == nil },
                set: { if !$0 { store.errorMessage = nil } }
            )
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(store.errorMessage ?? "")
        }
    }

    private func subtitle(_ visit: Visit) -> String {
        var text = visit.date.formatted(date: .abbreviated, time: .shortened)
        if visit.plan.totalArea > 0 { text += " · \(Format.area(visit.plan.totalArea))" }
        return text
    }
}
