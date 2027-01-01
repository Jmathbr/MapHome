import SwiftUI

struct Viewport: Equatable {
    var zoom: CGFloat = 1
    var pan: CGSize = .zero
}

/// Planta com zoom, arraste e toque. No planejamento, o arraste também move móveis.
struct PlanStage: View {
    @Binding var viewport: Viewport
    let bounds: PlanBounds?
    let insets: EdgeInsets
    let canvas: (Viewport) -> PlanCanvas
    let onTap: (CGPoint, PlanMapping) -> Void
    /// Devolve verdadeiro quando o dedo pegou um móvel ou uma parede.
    var onGrab: (CGPoint, PlanMapping) -> Bool = { _, _ in false }
    var onMove: (CGSize, PlanMapping) -> Void = { _, _ in }
    var onDrop: () -> Void = {}

    @GestureState private var isDragging = false
    @GestureState private var isPinching = false
    @State private var hasStarted = false
    @State private var isGrabbing = false
    @State private var panBase: CGSize?
    @State private var pinchBase: Viewport?

    var body: some View {
        GeometryReader { proxy in
            canvas(viewport)
                .contentShape(Rectangle())
                .gesture(drag(proxy.size))
                .simultaneousGesture(pinch)
                .simultaneousGesture(
                    SpatialTapGesture().onEnded { value in
                        if let map = mapping(proxy.size) { onTap(value.location, map) }
                    }
                )
        }
        .onChange(of: isDragging) { _, active in
            if !active { finishDrag() }
        }
        .onChange(of: isPinching) { _, active in
            if !active { pinchBase = nil }
        }
    }

    private func mapping(_ size: CGSize) -> PlanMapping? {
        PlanMapping(bounds: bounds, size: size, insets: insets, zoom: viewport.zoom, pan: viewport.pan)
    }

    private func drag(_ size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 5)
            .updating($isDragging) { _, state, _ in state = true }
            .onChanged { value in
                guard let map = mapping(size) else { return }
                if !hasStarted {
                    hasStarted = true
                    isGrabbing = pinchBase == nil && onGrab(value.startLocation, map)
                }
                if isGrabbing {
                    onMove(value.translation, map)
                } else if pinchBase != nil {
                    panBase = nil
                } else {
                    let base = panBase ?? CGSize(
                        width: viewport.pan.width - (hasPanned ? value.translation.width : 0),
                        height: viewport.pan.height - (hasPanned ? value.translation.height : 0)
                    )
                    panBase = base
                    hasPanned = true
                    viewport.pan = CGSize(
                        width: base.width + value.translation.width,
                        height: base.height + value.translation.height
                    )
                }
            }
    }

    /// Depois de uma pinça, o arraste continua de onde está, sem pular.
    @State private var hasPanned = false

    private var pinch: some Gesture {
        MagnifyGesture()
            .updating($isPinching) { _, state, _ in state = true }
            .onChanged { value in
                guard !isGrabbing else { return }
                let base = pinchBase ?? viewport
                pinchBase = base
                hasPanned = true
                let zoom = min(max(base.zoom * value.magnification, 0.5), 8)
                viewport = Viewport(zoom: zoom, pan: CGSize(
                    width: base.pan.width * zoom / base.zoom,
                    height: base.pan.height * zoom / base.zoom
                ))
            }
    }

    private func finishDrag() {
        if isGrabbing { onDrop() }
        hasStarted = false
        isGrabbing = false
        hasPanned = false
        panBase = nil
    }
}
