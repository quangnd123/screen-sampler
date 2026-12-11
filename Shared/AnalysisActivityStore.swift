import ActivityKit
import Foundation

enum AnalysisActivityStore {
    private static let updateLock = NSLock()
    private static var pendingUpdate: Task<Void, Never>?

    private static func update(_ state: AnalysisActivity.ContentState) {
        updateLock.lock()
        let previous = pendingUpdate
        pendingUpdate = Task {
            await previous?.value
            for activity in Activity<AnalysisActivity>.activities where activity.content.state != state {
                await activity.update(ActivityContent(state: state, staleDate: nil))
            }
        }
        updateLock.unlock()
    }

    static func publish(_ phase: String, nextAt: Date? = nil, startedAt: Date? = nil) {
        let shared = UserDefaults(suiteName: PrototypeConfig.appGroup)
        shared?.set(phase, forKey: "activityPhase")
        if let nextAt { shared?.set(nextAt.timeIntervalSince1970, forKey: "nextAnalysisAt") }
        else { shared?.removeObject(forKey: "nextAnalysisAt") }
        if let startedAt { shared?.set(startedAt.timeIntervalSince1970, forKey: "activityStartedAt") }
        else { shared?.removeObject(forKey: "activityStartedAt") }
        shared?.synchronize()
        let state = AnalysisActivity.ContentState(phase: phase, nextAt: nextAt, startedAt: startedAt)
        update(state)
    }

    static func startIfNeeded() {
        guard ActivityAuthorizationInfo().areActivitiesEnabled,
              Activity<AnalysisActivity>.activities.isEmpty else { return }
        let shared = UserDefaults(suiteName: PrototypeConfig.appGroup)
        shared?.synchronize()
        guard shared?.bool(forKey: "broadcastActive") == true else { return }
        let phase = shared?.string(forKey: "activityPhase") ?? "unsynced"
        let timestamp = shared?.double(forKey: "nextAnalysisAt") ?? 0
        let started = shared?.double(forKey: "activityStartedAt") ?? 0
        let state = AnalysisActivity.ContentState(phase: phase,
            nextAt: timestamp > 0 ? Date(timeIntervalSince1970: timestamp) : nil,
            startedAt: started > 0 ? Date(timeIntervalSince1970: started) : nil)
        do {
            _ = try Activity.request(attributes: AnalysisActivity(),
                                     content: ActivityContent(state: state, staleDate: nil), pushType: nil)
        } catch {
            ActivityLog.append("ERROR", message: "Live Activity: \(error.localizedDescription)")
        }
    }

    static func syncFromSharedState() {
        let shared = UserDefaults(suiteName: PrototypeConfig.appGroup)
        shared?.synchronize()
        guard shared?.bool(forKey: "broadcastActive") == true else { return }
        let phase = shared?.string(forKey: "activityPhase") ?? "unsynced"
        let next = shared?.double(forKey: "nextAnalysisAt") ?? 0
        let started = shared?.double(forKey: "activityStartedAt") ?? 0
        let state = AnalysisActivity.ContentState(phase: phase,
            nextAt: next > 0 ? Date(timeIntervalSince1970: next) : nil,
            startedAt: started > 0 ? Date(timeIntervalSince1970: started) : nil)
        update(state)
    }

    static func endAll() {
        guard !Activity<AnalysisActivity>.activities.isEmpty else { return }
        Task {
            await endAllActivities()
        }
    }

    static func endAllAndWait() {
        let finished = DispatchSemaphore(value: 0)
        Task.detached {
            await endAllActivities(logEmpty: true)
            finished.signal()
        }
        if finished.wait(timeout: .now() + 3) == .timedOut {
            ActivityLog.append("ERROR", message: "Không kịp kết thúc Live Activity trước khi extension đóng")
        }
    }

    private static func endAllActivities(logEmpty: Bool = false) async {
        await pendingUpdateSnapshot()?.value
        let activities = Activity<AnalysisActivity>.activities
        if logEmpty || !activities.isEmpty {
            ActivityLog.append("ACTIVITY_END", message: "Kết thúc \(activities.count) Live Activity")
        }
        for activity in activities {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
    }

    private static func pendingUpdateSnapshot() -> Task<Void, Never>? {
        updateLock.lock()
        let previous = pendingUpdate
        updateLock.unlock()
        return previous
    }
}
