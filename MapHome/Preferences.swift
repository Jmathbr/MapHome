import SwiftUI

struct PlanLayers: Codable, Equatable {
    var furniture = true
    var fixtures = true
    var measures = true
    var names = true
    var media = false
}

enum PlanMode: String, Hashable {
    case plan
    case model
}

/// Escolhas da tela de Configurações, guardadas no aparelho.
@MainActor
final class Preferences: ObservableObject {
    enum Look: String { case automatic, light, dark }
    enum Layout: String { case list, cards }

    @Published var look: Look { didSet { defaults.set(look.rawValue, forKey: "look") } }
    @Published var layout: Layout { didSet { defaults.set(layout.rawValue, forKey: "layout") } }
    @Published var start: PlanMode { didSet { defaults.set(start.rawValue, forKey: "start") } }
    @Published var layers: PlanLayers {
        didSet { defaults.set(try? JSONEncoder().encode(layers), forKey: "layers") }
    }

    private let defaults = UserDefaults.standard

    init() {
        let saved = UserDefaults.standard
        look = Look(rawValue: saved.string(forKey: "look") ?? "") ?? .automatic
        layout = Layout(rawValue: saved.string(forKey: "layout") ?? "") ?? .list
        start = PlanMode(rawValue: saved.string(forKey: "start") ?? "") ?? .plan
        layers = saved.data(forKey: "layers")
            .flatMap { try? JSONDecoder().decode(PlanLayers.self, from: $0) } ?? PlanLayers()
    }

    /// Automático segue o aparelho.
    var colorScheme: ColorScheme? {
        switch look {
        case .automatic: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}
