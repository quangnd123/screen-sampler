import ActivityKit
import Foundation

struct AnalysisActivity: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var phase: String
        var nextAt: Date?
        var startedAt: Date?
    }

    var title = "ScreenSampler"
}
