import Foundation

enum AnalysisStatusStore {
    static func publish(_ phase: String, nextAt: Date? = nil) {
        let shared = UserDefaults(suiteName: PrototypeConfig.appGroup)
        shared?.set(phase, forKey: "analysisPhase")
        if let nextAt { shared?.set(nextAt.timeIntervalSince1970, forKey: "nextAnalysisAt") }
        else { shared?.removeObject(forKey: "nextAnalysisAt") }
        shared?.synchronize()
    }
}
