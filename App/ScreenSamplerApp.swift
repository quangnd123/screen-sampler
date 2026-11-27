import SwiftUI
import UserNotifications

final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    var selectedRequestID: String?
    var onSelect: ((String) -> Void)?

    func application(_ application: UIApplication, willFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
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
    var body: some Scene {
        WindowGroup { ContentView(delegate: delegate) }
    }
}
