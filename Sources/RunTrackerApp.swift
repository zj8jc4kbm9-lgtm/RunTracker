import SwiftUI
extension Color {
    static let runPanel = Color(red: 0.09, green: 0.095, blue: 0.09)
    static let runAccent = Color(red: 196/255.0, green: 248/255.0, blue: 59/255.0)
}
@main struct RunTrackerApp: App {
    init() { OfflineMapStyle.configure() }
    var body: some Scene {
        WindowGroup { ContentView().preferredColorScheme(.dark).tint(.runAccent) }
    }
}
