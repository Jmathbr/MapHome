import RoomPlan
import SwiftUI

private struct CaptureContainer: UIViewRepresentable {
    let view: RoomCaptureView

    func makeUIView(context: Context) -> RoomCaptureView { view }
    func updateUIView(_ uiView: RoomCaptureView, context: Context) {}
}

struct ScanView: View {
    @EnvironmentObject private var store: VisitStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var controller = ScanController()
    @State private var visit: Visit
    @State private var confirmExit = false

    init(visit: Visit) {
        _visit = State(initialValue: visit)
    }

    var body: some View {
        ZStack {
            CaptureContainer(view: controller.captureView)
                .ignoresSafeArea()

            VStack {
                HStack {
                    Button("Sair") { confirmExit = true }
                        .buttonStyle(.bordered)
                        .disabled(controller.phase == .merging)
                    Spacer()
                    Text(visit.isSingleRoom ? visit.name : "Cômodos: \(controller.rooms.count)")
                        .lineLimit(1)
                        .font(.subheadline.bold())
                        .padding(8)
                        .background(.ultraThinMaterial, in: Capsule())
                }
                Spacer()
                controls
            }
            .padding()
        }
        .task { await controller.begin() }
        .onDisappear { controller.end() }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .background { controller.appWentToBackground() }
        }
        .onChange(of: controller.rooms.count) { _, _ in saveProgress() }
        .confirmationDialog("Sair do escaneamento?", isPresented: $confirmExit, titleVisibility: .visible) {
            Button("Sair", role: .destructive) { dismiss() }
            Button("Continuar aqui", role: .cancel) {}
        } message: {
            Text(controller.rooms.isEmpty
                 ? "Nenhum cômodo foi concluído ainda."
                 : "Os cômodos concluídos já estão salvos. O cômodo atual será perdido.")
        }
    }

    @ViewBuilder
    private var controls: some View {
        switch controller.phase {
        case .preparing:
            ProgressView("Preparando a câmera…").panel()

        case .scanning:
            Button("Concluir este cômodo") { controller.finishRoom() }
                .buttonStyle(MainButtonStyle())

        case .processing:
            ProgressView("Processando o cômodo…").panel()

        case .merging:
            ProgressView("Montando a planta…").panel()

        case .reviewing:
            VStack(spacing: 12) {
                if controller.canContinue {
                    Text(visit.isSingleRoom
                         ? "Cômodo medido. Finalize para ver a planta."
                         : "Vá até o próximo cômodo sem bloquear o celular nem sair do app.")
                        .font(.footnote)
                        .multilineTextAlignment(.center)
                    if !visit.isSingleRoom {
                        Button("Escanear próximo cômodo") { controller.scanRoom() }
                            .buttonStyle(.bordered)
                    }
                    Button("Refazer este cômodo") { controller.redoLastRoom() }
                        .buttonStyle(.bordered)
                } else {
                    interruptedText
                }
                finishButton
            }
            .panel()

        case .failed(let message):
            VStack(spacing: 12) {
                Text(message)
                    .font(.footnote)
                    .multilineTextAlignment(.center)
                if controller.canContinue {
                    Button("Tentar de novo") { controller.scanRoom() }
                        .buttonStyle(.bordered)
                } else if !controller.rooms.isEmpty {
                    interruptedText
                }
                if !controller.rooms.isEmpty { finishButton }
            }
            .panel()
        }
    }

    private var interruptedText: some View {
        Text("O app saiu da tela e perdeu a posição. Finalize com os cômodos já feitos; para os outros, faça um novo escaneamento.")
            .font(.footnote)
            .multilineTextAlignment(.center)
    }

    private var finishButton: some View {
        Button("Finalizar e ver a planta") {
            Task { await finish() }
        }
        .buttonStyle(MainButtonStyle())
    }

    /// Salva a cada cômodo, para uma falha não custar a visita inteira.
    private func saveProgress() {
        guard !controller.rooms.isEmpty else { return }
        setPlan(PlanBuilder.build(from: controller.rooms))
        store.save(visit)
        store.saveRawRooms(controller.rooms, for: visit.id)
    }

    /// Em um cômodo avulso, o cômodo leva o nome que o usuário escolheu.
    private func setPlan(_ plan: FloorPlan) {
        visit.plan = plan
        if visit.isSingleRoom, visit.plan.rooms.count == 1 { visit.plan.rooms[0].name = visit.name }
    }

    private func finish() async {
        if let structure = await controller.merge() {
            setPlan(PlanBuilder.build(from: structure))
            store.save(visit)
            store.saveModel(for: visit.id) { try structure.export(to: $0) }
        } else {
            store.errorMessage = "Os cômodos não puderam ser unidos automaticamente. A planta mostra cada um como foi escaneado, sem o modelo 3D."
        }
        dismiss()
    }
}

private extension View {
    func panel() -> some View {
        padding()
            .frame(maxWidth: .infinity)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
    }
}
