import ARKit
import AVFoundation
import RoomPlan
import UIKit

/// Recebe o resultado de cada cômodo. O RoomPlan exige NSCoding aqui, mesmo
/// que o objeto nunca seja arquivado.
@objc(MapHomeCaptureDelegate)
final class CaptureDelegate: NSObject, RoomCaptureViewDelegate {
    var onResult: ((CapturedRoom?, Error?) -> Void)?

    override init() {
        super.init()
    }

    required init?(coder: NSCoder) {
        super.init()
    }

    func encode(with coder: NSCoder) {}

    func captureView(shouldPresent roomDataForProcessing: CapturedRoomData, error: Error?) -> Bool {
        if let error {
            deliver(nil, error)
            return false
        }
        return true
    }

    func captureView(didPresent processedResult: CapturedRoom, error: Error?) {
        deliver(error == nil ? processedResult : nil, error)
    }

    private func deliver(_ room: CapturedRoom?, _ error: Error?) {
        DispatchQueue.main.async { self.onResult?(room, error) }
    }
}

/// Conduz o escaneamento cômodo a cômodo, mantendo a mesma sessão de AR para
/// que todos fiquem no mesmo sistema de coordenadas.
@MainActor
final class ScanController: ObservableObject {
    enum Phase: Equatable {
        case preparing
        case scanning
        case processing
        case reviewing
        case merging
        case failed(String)
    }

    @Published private(set) var phase: Phase = .preparing
    @Published private(set) var rooms: [CapturedRoom] = []
    /// Falso depois que o app sai da tela: a posição se perde e um novo cômodo
    /// ficaria desalinhado dos anteriores.
    @Published private(set) var canContinue = true

    let captureView = RoomCaptureView(frame: .zero)
    private let captureDelegate = CaptureDelegate()

    init() {
        captureView.delegate = captureDelegate
        captureDelegate.onResult = { [weak self] room, error in
            MainActor.assumeIsolated {
                self?.receive(room, error)
            }
        }
    }

    func begin() async {
        guard phase == .preparing else { return }
        guard await AVCaptureDevice.requestAccess(for: .video) else {
            canContinue = false
            phase = .failed("O Metragem precisa da câmera. Libere em Ajustes › Apps › Metragem.")
            return
        }
        scanRoom()
    }

    func scanRoom() {
        guard canContinue else { return }
        UIApplication.shared.isIdleTimerDisabled = true
        phase = .scanning
        captureView.captureSession.run(configuration: RoomCaptureSession.Configuration())
    }

    func finishRoom() {
        guard phase == .scanning else { return }
        phase = .processing
        captureView.captureSession.stop(pauseARSession: false)
    }

    func redoLastRoom() {
        guard canContinue, !rooms.isEmpty else { return }
        rooms.removeLast()
        scanRoom()
    }

    func appWentToBackground() {
        guard phase != .preparing, phase != .merging else { return }
        canContinue = false
        finishRoom()
    }

    /// Junta os cômodos. Se a junção falhar, devolve nil e fica valendo a
    /// planta feita com os cômodos separados.
    func merge() async -> CapturedStructure? {
        phase = .merging
        end()
        let builder = StructureBuilder(options: [.beautifyObjects])
        return try? await builder.capturedStructure(from: rooms)
    }

    func end() {
        if phase == .scanning {
            captureView.captureSession.stop()
        }
        captureView.captureSession.arSession.pause()
        UIApplication.shared.isIdleTimerDisabled = false
    }

    private func receive(_ room: CapturedRoom?, _ error: Error?) {
        // O usuário pode ter saído enquanto o cômodo era processado.
        guard phase == .processing || phase == .scanning else { return }
        if let room {
            rooms.append(room)
            phase = .reviewing
        } else {
            phase = .failed(error?.localizedDescription ?? "Não foi possível processar este cômodo.")
        }
    }
}
