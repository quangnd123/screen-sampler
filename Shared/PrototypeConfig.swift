import Foundation

enum PrototypeConfig {
    // SideStore adds the signing suffix to the App Group at install time.
    static let appGroup = "group.com.example.VocabReminder.5LR6Q5SV66"
    static let backendURL = URL(string: "http://100.99.124.75:8000/analyze")!
    static let scaleHeight: Int? = 960
    static let videoFPS = 1
    static let bufferSeconds = 3.0
    static let sendInterval = 10.0
    static func currentSendInterval() -> Double {
        let value = UserDefaults(suiteName: appGroup)?.double(forKey: "sendInterval") ?? 0
        return (10...120).contains(value) ? value : sendInterval
    }
    static let clientDeadline = 15.0
    static let jpegQuality: CGFloat = 0.8
    static let maxResults = logMax
    static let logMax = 100
}
