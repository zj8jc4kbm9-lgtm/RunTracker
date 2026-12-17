import ActivityKit
import WidgetKit
import SwiftUI
import AppIntents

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
struct TrackerWidgets: WidgetBundle {
    var body: some Widget {
        WeeklyWidget()
        RunWidget()
    }
}

struct RunWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: RunActivityAttributes.self) { context in
            VStack(spacing: 10) {
            HStack {
                VStack(alignment: .leading) {
                    Label(context.state.runningSince == nil ? "Пауза" : "Бег", systemImage: "figure.run")
                        .font(.caption).foregroundStyle(.secondary)
                    Text(context.state.units.distance(context.state.distanceMeters))
                        .font(.title.bold()).monospacedDigit()
                }
                Spacer()
                VStack(alignment: .trailing) {
                    RunTimer(state: context.state).font(.title3.bold())
                    Text("\(pace(context.state.units.pace(context.state.currentPace))) мин/\(context.state.units.label)").font(.caption)
                }
            }
            HStack {
                if let remaining = context.state.remainingMeters {
                    Text("Осталось " + context.state.units.distance(remaining)).font(.caption)
                }
                Spacer()
                Button(intent: ToggleRunPauseIntent()) {
                    Label(context.state.runningSince == nil ? "Продолжить" : "Пауза",
                          systemImage: context.state.runningSince == nil ? "play.fill" : "pause.fill")
                        .font(.subheadline.weight(.semibold))
                }.buttonStyle(.bordered)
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
                        Text(context.state.units.distance(context.state.distanceMeters)).bold()
                    }
                }
                DynamicIslandExpandedRegion(.trailing) {
                    VStack(alignment: .trailing) {
                        Text("Время").font(.caption2)
                        RunTimer(state: context.state).font(.headline)
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    HStack {
                        Text("\(pace(context.state.units.pace(context.state.currentPace))) мин/\(context.state.units.label)").font(.caption)
                        if let remaining = context.state.remainingMeters {
                            Text("Ост. " + context.state.units.distance(remaining)).font(.caption2)
                        }
                        Spacer()
                        Button(intent: ToggleRunPauseIntent()) {
                            Image(systemName: context.state.runningSince == nil ? "play.fill" : "pause.fill")
                                .padding(6)
                        }.buttonStyle(.bordered)
                    }
                }
            } compactLeading: {
                Image(systemName: "figure.run").foregroundStyle(Color(red: 0.77, green: 0.97, blue: 0.23))
            } compactTrailing: {
                Text(context.state.units.distance(context.state.distanceMeters)).monospacedDigit()
            } minimal: {
                Image(systemName: "figure.run")
            }
        }
    }
}
