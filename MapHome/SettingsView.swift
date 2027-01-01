import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var preferences: Preferences

    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "–"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                Text("Configurações").font(.system(size: 34, weight: .bold)).tracking(-1)
                    .accessibilityAddTraits(.isHeader)

                title("Aparência")
                SlidingPicker(
                    options: [(.automatic, "Automático"), (.light, "Claro"), (.dark, "Escuro")],
                    selection: $preferences.look
                )
                title("Layout de Meus espaços")
                SlidingPicker(options: [(.list, "Lista"), (.cards, "Cartões")], selection: $preferences.layout)
                title("Abrir os espaços em")
                SlidingPicker(options: [(.plan, "Planta"), (.model, "3D")], selection: $preferences.start)

                title("Mostrar na planta")
                VStack(spacing: 0) { LayerToggles(layers: $preferences.layers) }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 2)
                    .cardSurface(22)

                title("Sobre")
                about
                Text("Plantas, fotos, vídeos e notas ficam só neste iPhone. Se você apagar o aplicativo, eles somem junto.")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.muted)
                    .padding(.horizontal, 4)
            }
            .padding(.horizontal, 20)
            .padding(.top, 20)
            .padding(.bottom, 110)
        }
    }

    private func title(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(Theme.muted)
            .padding(.top, 14)
            .padding(.leading, 4)
            .accessibilityAddTraits(.isHeader)
    }

    private var about: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                Image("Logo")
                    .resizable()
                    .frame(width: 60, height: 60)
                    .clipShape(RoundedRectangle(cornerRadius: 13.5, style: .continuous))
                    .accessibilityHidden(true)
                Text("Metragem").font(.system(size: 21, weight: .bold))
                Spacer()
            }
            .padding(.vertical, 14)
            Divider()
            HStack {
                Text("Versão")
                Spacer()
                Text(version).foregroundStyle(Theme.muted)
            }
            .frame(minHeight: 52)
            Divider()
            if let url = URL(string: "https://github.com/Jmathbr") {
                Link(destination: url) {
                    HStack {
                        Text("Criador").foregroundStyle(Theme.ink)
                        Spacer()
                        Text("github.com/Jmathbr ↗").fontWeight(.semibold).foregroundStyle(Theme.link)
                    }
                    .frame(minHeight: 52)
                }
            }
        }
        .padding(.horizontal, 16)
        .cardSurface(22)
    }
}
