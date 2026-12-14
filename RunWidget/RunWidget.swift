import ActivityKit
import WidgetKit
import SwiftUI

private func clock(_ seconds: Double) -> String {
    let n = max(0, Int(seconds))
    return String(format: "%d:%02d:%02d", n / 3600, (n / 60) % 60, n % 60)
}
private func pace(_ seconds: Double?) -> String {
    guard let seconds, seconds.isFinite, seconds > 0 else { return "—" }
    let n = Int(seconds.rounded())
    return String(format: "%d:%02d", n / 60, n % 60)
}
private struct RunTimer: View {
    let state: RunActivityAttributes.ContentState
    var body: some View {
        if let since = state.runningSince {
            Text(since, style: .timer).monospacedDigit()
        } else {
            Text(clock(state.elapsedSeconds)).monospacedDigit()
        }
    }
}

@main
struct RunWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: RunActivityAttributes.self) { context in
            HStack {
                VStack(alignment: .leading) {
                    Label(context.state.runningSince == nil ? "Пауза" : "Бег", systemImage: "figure.run")
                        .font(.caption).foregroundStyle(.secondary)
                    Text(String(format: "%.2f км", context.state.distanceMeters / 1000))
                        .font(.title.bold()).monospacedDigit()
                }
                Spacer()
                VStack(alignment: .trailing) {
                    RunTimer(state: context.state).font(.title3.bold())
                    Text("\(pace(context.state.averagePace)) мин/км").font(.caption)
                }
            }.padding()
            .activityBackgroundTint(.white)
            .activitySystemActionForegroundColor(.black)
            .foregroundStyle(.black)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    VStack(alignment: .leading) {
                        Text("Дистанция").font(.caption2)
                        Text(String(format: "%.2f км", context.state.distanceMeters / 1000)).bold()
                    }
                }
                DynamicIslandExpandedRegion(.trailing) {
                    VStack(alignment: .trailing) {
                        Text("Время").font(.caption2)
                        RunTimer(state: context.state).font(.headline)
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    Text("\(context.state.runningSince == nil ? "Пауза · " : "")\(pace(context.state.averagePace)) мин/км")
                }
            } compactLeading: {
                Image(systemName: "figure.run").foregroundStyle(Color(red: 0.77, green: 0.97, blue: 0.23))
            } compactTrailing: {
                Text(String(format: "%.1f км", context.state.distanceMeters / 1000)).monospacedDigit()
            } minimal: {
                Image(systemName: "figure.run")
            }
        }
    }
}
