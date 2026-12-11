import ActivityKit
import SwiftUI
import WidgetKit

@main
struct AnalysisWidgetBundle: WidgetBundle {
    var body: some Widget { AnalysisWidget() }
}

struct AnalysisWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: AnalysisActivity.self) { context in
            HStack(spacing: 10) {
                Image(systemName: symbol(for: context.state.phase))
                    .foregroundStyle(color(for: context.state.phase))
                Text(label(for: context.state.phase))
                Spacer(minLength: 8)
                clock(context.state)
            }
            .font(.headline)
            .padding()
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label("ScreenSampler", systemImage: "text.book.closed")
                }
                DynamicIslandExpandedRegion(.center) {
                    Text(label(for: context.state.phase))
                        .font(.headline)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    clock(context.state)
                }
            } compactLeading: {
                Image(systemName: symbol(for: context.state.phase))
                    .foregroundStyle(color(for: context.state.phase))
            } compactTrailing: {
                clock(context.state)
                    .font(.caption.monospacedDigit())
            } minimal: {
                Image(systemName: symbol(for: context.state.phase))
                    .foregroundStyle(color(for: context.state.phase))
            }
        }
    }

    private func clock(_ state: AnalysisActivity.ContentState) -> some View {
        Group {
            if state.phase == "waiting", let nextAt = state.nextAt {
                Text(timerInterval: Date()...max(Date(), nextAt), countsDown: true)
                    .monospacedDigit()
            } else if (state.phase == "sending" || state.phase == "analyzing"), let startedAt = state.startedAt {
                Text(timerInterval: startedAt...startedAt.addingTimeInterval(3600), countsDown: false, showsHours: false)
                    .monospacedDigit()
            } else {
                Text("—")
            }
        }
    }

    private func label(for phase: String) -> String {
        switch phase {
        case "waiting": "Lượt tiếp theo"
        case "sending": "Đang gửi"
        case "analyzing": "Đang phân tích"
        case "paused": "Tạm dừng"
        default: "Chưa đồng bộ"
        }
    }

    private func symbol(for phase: String) -> String {
        switch phase {
        case "waiting": "circle.fill"
        case "sending": "arrow.up"
        case "analyzing": "magnifyingglass"
        default: "pause.fill"
        }
    }

    private func color(for phase: String) -> Color {
        phase == "waiting" ? .green : .primary
    }
}
