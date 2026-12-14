import SwiftUI

struct MapLayerPicker: View {
    @Binding var isSatellite: Bool

    var body: some View {
        Menu {
            Button {
                isSatellite = false
            } label: {
                Label("Стандартная", systemImage: "map")
            }

            Button {
                isSatellite = true
            } label: {
                Label("Спутник", systemImage: "globe.americas.fill")
            }
        } label: {
            Image(systemName: isSatellite ? "globe.americas.fill" : "map.fill")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.primary)
                .padding(11)
                .background(.regularMaterial, in: Circle())
        }
        .accessibilityLabel("Выбрать тип карты")
    }
}
