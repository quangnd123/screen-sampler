import ActivityKit
import Foundation

struct AnalysisActivity: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var phase: String
        var nextAt: Date?
    }

    var title = "ScreenSampler"
}
