import SwiftUI
extension Color {
    static let runAccent = Color(red: 196/255.0, green: 248/255.0, blue: 59/255.0)
}
@main struct RunTrackerApp: App {
    var body: some Scene {
        WindowGroup { ContentView().preferredColorScheme(.light) }
    }
}
