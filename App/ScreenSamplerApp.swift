import SwiftUI
import UserNotifications

final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    var selectedRequestID: String?
    var onSelect: ((String) -> Void)?

    func application(_ application: UIApplication, willFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        UserDefaults(suiteName: PrototypeConfig.appGroup)?.set(!application.isProtectedDataAvailable, forKey: "deviceLocked")
        return true
    }

    func applicationProtectedDataWillBecomeUnavailable(_ application: UIApplication) {
        UserDefaults(suiteName: PrototypeConfig.appGroup)?.set(true, forKey: "deviceLocked")
    }

    func applicationProtectedDataDidBecomeAvailable(_ application: UIApplication) {
        UserDefaults(suiteName: PrototypeConfig.appGroup)?.set(false, forKey: "deviceLocked")
    }

    func applicationDidEnterBackground(_ application: UIApplication) {
        UserDefaults(suiteName: PrototypeConfig.appGroup)?.set(false, forKey: "appOpen")
    }

    func applicationDidBecomeActive(_ application: UIApplication) {
        let shared = UserDefaults(suiteName: PrototypeConfig.appGroup)
        shared?.set(true, forKey: "appOpen")
        shared?.set(!application.isProtectedDataAvailable, forKey: "deviceLocked")
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification, withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
        ActivityLog.append("NOTIFICATION_PRESENT", requestID: notification.request.identifier, message: "iOS yêu cầu app hiển thị banner")
        center.getNotificationSettings { settings in
            ActivityLog.append("NOTIFICATION_SETTINGS", requestID: notification.request.identifier,
                               message: "alert=\(settings.alertSetting == .enabled), banner=\(settings.alertStyle != .none), summary=\(settings.scheduledDeliverySetting == .enabled)")
        }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse, withCompletionHandler completionHandler: @escaping () -> Void) {
        if let id = response.notification.request.content.userInfo["request_id"] as? String {
            DispatchQueue.main.async {
                self.selectedRequestID = id
                self.onSelect?(id)
            }
        }
        completionHandler()
    }
}

@main
struct ScreenSamplerApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @Environment(\.scenePhase) private var scenePhase
    var body: some Scene {
        WindowGroup {
            ContentView(delegate: delegate)
                .onAppear { setAppOpen(scenePhase != .background) }
                .onChange(of: scenePhase) { _, phase in setAppOpen(phase != .background) }
                .onReceive(Timer.publish(every: 1, on: .main, in: .common).autoconnect()) { _ in
                    let shared = UserDefaults(suiteName: PrototypeConfig.appGroup)
                    shared?.synchronize()
                    if shared?.bool(forKey: "broadcastActive") == true {
                        AnalysisActivityStore.startIfNeeded()
                        AnalysisActivityStore.syncFromSharedState()
                    } else {
                        AnalysisActivityStore.endAll()
                    }
                }
        }
    }

    private func setAppOpen(_ open: Bool) {
        let shared = UserDefaults(suiteName: PrototypeConfig.appGroup)
        shared?.set(open, forKey: "appOpen")
        if open { shared?.set(!UIApplication.shared.isProtectedDataAvailable, forKey: "deviceLocked") }
        AnalysisActivityStore.startIfNeeded()
        AnalysisActivityStore.syncFromSharedState()
    }
}
