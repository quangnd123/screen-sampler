import Foundation

enum PrototypeConfig {
    static let appGroup = "group.com.example.ScreenSampler"
    static let backendURL = URL(string: "http://100.99.124.75:8000/analyze")!
    static let scaleHeight: Int? = 960
    static let videoFPS = 1
    static let bufferSeconds = 3.0
    static let sendInterval = 15.0
    static let clientDeadline = 14.0
    static let jpegQuality: CGFloat = 0.8
    static let maxResults = 5
    static let logMax = 100
}
