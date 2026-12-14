import SwiftUI

struct UserLocationMapDot: View {
    var body: some View {
        ZStack {
            Circle()
                .fill(.white)
                .frame(width: 24, height: 24)
            Circle()
                .fill(.blue)
                .frame(width: 16, height: 16)
            Circle()
                .stroke(.white.opacity(0.8), lineWidth: 1.5)
                .frame(width: 24, height: 24)
        }
        .shadow(color: .black.opacity(0.3), radius: 3)
    }
}

struct RouteEndpointMapDot: View {
    let label: String
    let color: Color

    var body: some View {
        Text(label)
            .font(.caption2.bold())
            .foregroundStyle(.white)
            .frame(width: 24, height: 24)
            .background(color, in: Circle())
            .overlay(Circle().stroke(.white, lineWidth: 2))
            .shadow(color: .black.opacity(0.25), radius: 3)
    }
}

struct KilometerMapBadge: View {
    let kilometer: Int

    var body: some View {
        Text("\(kilometer) км")
            .font(.caption2.bold())
            .foregroundStyle(.white)
            .padding(.horizontal, 7)
            .padding(.vertical, 5)
            .background(.black.opacity(0.78), in: Capsule())
            .overlay(Capsule().stroke(.white.opacity(0.85), lineWidth: 1))
            .shadow(color: .black.opacity(0.25), radius: 3)
    }
}
