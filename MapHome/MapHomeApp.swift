import SwiftUI

@main
struct MapHomeApp: App {
    @StateObject private var store = VisitStore()
    @StateObject private var preferences = Preferences()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .environmentObject(preferences)
                .preferredColorScheme(preferences.colorScheme)
                .tint(Theme.link)
        }
    }
}

struct RootView: View {
    private enum Tab { case home, settings }

    @EnvironmentObject private var store: VisitStore
    @EnvironmentObject private var preferences: Preferences
    @State private var tab: Tab = .home
    @State private var path: [UUID] = []
    @State private var choosesScan = false
    @State private var nextScan: Visit?
    @State private var scanning: Visit?
    @State private var lastScan: UUID?

    var body: some View {
        NavigationStack(path: $path) {
            ZStack(alignment: .bottom) {
                if tab == .home {
                    HomeView { path.append($0) }
                } else {
                    SettingsView()
                }
                navigation
            }
            .background(Theme.paper.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: UUID.self) { id in
                if let visit = store.visits.first(where: { $0.id == id }) {
                    VisitDetailView(visit: visit, start: preferences.start)
                }
            }
        }
        .foregroundStyle(Theme.ink)
        .sheet(isPresented: $choosesScan, onDismiss: startScan) {
            NewScanSheet { nextScan = $0 }.sheetStyle()
        }
        .fullScreenCover(item: $scanning, onDismiss: openLastScan) { ScanView(visit: $0) }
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

    private var navigation: some View {
        HStack(spacing: 4) {
            DockButton(title: "Espaços", icon: "house", isOn: tab == .home) { tab = .home }
            DockButton(title: "Escanear", icon: "viewfinder", isMain: true) { choosesScan = true }
            DockButton(title: "Configurações", icon: "slider.horizontal.3", isOn: tab == .settings) { tab = .settings }
        }
        .padding(6)
        .glass(26)
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }

    /// A câmera só abre depois que a folha terminou de fechar.
    private func startScan() {
        guard let visit = nextScan else { return }
        nextScan = nil
        lastScan = visit.id
        scanning = visit
    }

    private func openLastScan() {
        guard let id = lastScan else { return }
        lastScan = nil
        if store.visits.contains(where: { $0.id == id }) {
            tab = .home
            path = [id]
        }
    }
}
