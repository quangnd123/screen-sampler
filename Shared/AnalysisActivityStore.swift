import ActivityKit
import Foundation

enum AnalysisActivityStore {
    private static var extensionActivity: Activity<AnalysisActivity>?

    static func startExtensionExperiment() {
        ActivityLog.append("EXT_ACTIVITY_AUTH", message: "enabled=\(ActivityAuthorizationInfo().areActivitiesEnabled)")
        let state = AnalysisActivity.ContentState(phase: "paused", nextAt: nil, startedAt: nil)
        do {
            let activity = try Activity.request(attributes: AnalysisActivity(),
                content: ActivityContent(state: state, staleDate: nil), pushType: nil)
            extensionActivity = activity
            ActivityLog.append("EXT_ACTIVITY_CREATED", message: activity.id)
        } catch {
            ActivityLog.append("EXT_ACTIVITY_CREATE_FAILED", message: error.localizedDescription)
        }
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
        Task {
            if let activity = extensionActivity {
                await activity.update(ActivityContent(state: state, staleDate: nil))
                ActivityLog.append("EXT_ACTIVITY_UPDATE_SENT", message: "\(activity.id): \(phase)")
            }
            for activity in Activity<AnalysisActivity>.activities where activity.id != extensionActivity?.id {
                await activity.update(ActivityContent(state: state, staleDate: nil))
            }
        }
    }

    static func startIfNeeded() {
        let shared = UserDefaults(suiteName: PrototypeConfig.appGroup)
        guard shared?.bool(forKey: "extensionActivityExperiment") != true else { return }
        guard ActivityAuthorizationInfo().areActivitiesEnabled,
              Activity<AnalysisActivity>.activities.isEmpty else { return }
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
        guard shared?.bool(forKey: "extensionActivityExperiment") != true else { return }
        guard shared?.bool(forKey: "broadcastActive") == true else { return }
        let phase = shared?.string(forKey: "activityPhase") ?? "unsynced"
        let next = shared?.double(forKey: "nextAnalysisAt") ?? 0
        let started = shared?.double(forKey: "activityStartedAt") ?? 0
        let state = AnalysisActivity.ContentState(phase: phase,
            nextAt: next > 0 ? Date(timeIntervalSince1970: next) : nil,
            startedAt: started > 0 ? Date(timeIntervalSince1970: started) : nil)
        Task {
            for activity in Activity<AnalysisActivity>.activities where activity.content.state != state {
                await activity.update(ActivityContent(state: state, staleDate: nil))
            }
        }
    }

    static func showUnsynced() {
        let shared = UserDefaults(suiteName: PrototypeConfig.appGroup)
        shared?.synchronize()
        guard shared?.bool(forKey: "extensionActivityExperiment") != true else { return }
        guard shared?.bool(forKey: "broadcastActive") == true else { return }
        let state = AnalysisActivity.ContentState(phase: "unsynced", nextAt: nil, startedAt: nil)
        Task {
            for activity in Activity<AnalysisActivity>.activities {
                await activity.update(ActivityContent(state: state, staleDate: nil))
            }
        }
    }

    static func endAll() {
        Task {
            if let activity = extensionActivity {
                await activity.end(nil, dismissalPolicy: .immediate)
                extensionActivity = nil
            }
            for activity in Activity<AnalysisActivity>.activities {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
        }
    }
}
