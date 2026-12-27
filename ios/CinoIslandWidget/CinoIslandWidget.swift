import ActivityKit
import SwiftUI
import WidgetKit

@main
struct CinoIslandWidgetBundle: WidgetBundle {
    var body: some Widget {
        CinoIslandLiveActivity()
    }
}

struct CinoIslandLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: CinoIslandAttributes.self) { context in
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(context.state.cat).font(.title2)
                    Text(context.attributes.appName).font(.headline)
                    Spacer()
                    clock(context.state)
                }
                Text(context.state.preview)
                    .font(.subheadline)
                    .lineLimit(2)
                Text(context.state.status)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .padding()
            .activityBackgroundTint(.black)
            .activitySystemActionForegroundColor(.white)
            .widgetURL(URL(string: "cinoisland://chat"))
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Text(context.state.cat).font(.system(size: 27))
                }
                DynamicIslandExpandedRegion(.trailing) {
                    clock(context.state).font(.system(size: 19, weight: .semibold, design: .rounded))
                }
                DynamicIslandExpandedRegion(.center) {
                    Text("CinoIsland").font(.caption.weight(.semibold))
                        .foregroundStyle(accent(context.state))
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(context.state.preview)
                            .font(.subheadline)
                            .lineLimit(2)
                        HStack {
                            Text(context.state.status)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Label("Open chat", systemImage: "bubble.left.and.bubble.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(accent(context.state))
                        }
                    }
                }
            } compactLeading: {
                Text(context.state.cat).font(.system(size: 16))
            } compactTrailing: {
                clock(context.state).font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(accent(context.state))
            } minimal: {
                Text(context.state.cat).font(.system(size: 15))
            }
            .keylineTint(accent(context.state))
            .widgetURL(URL(string: "cinoisland://chat"))
        }
    }

    @ViewBuilder
    private func clock(_ state: CinoIslandAttributes.ContentState) -> some View {
        if state.showSeconds {
            Text(Date.now, format: Date.FormatStyle().hour(.defaultDigits(amPM: state.clock24h ? .omitted : .abbreviated)).minute().second())
        } else {
            Text(Date.now, format: Date.FormatStyle().hour(.defaultDigits(amPM: state.clock24h ? .omitted : .abbreviated)).minute())
        }
    }

    private func accent(_ state: CinoIslandAttributes.ContentState) -> Color {
        let value = state.accentHex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        let number = UInt64(value, radix: 16) ?? 0xB2F56B
        return Color(
            red: Double((number >> 16) & 0xFF) / 255,
            green: Double((number >> 8) & 0xFF) / 255,
            blue: Double(number & 0xFF) / 255
        )
    }
}
