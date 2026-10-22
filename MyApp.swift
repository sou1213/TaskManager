import SwiftUI

@main
struct MyApp: App {
    @UIApplicationDelegateAdaptor(PlannerApplicationDelegate.self) private var appDelegate
    var body: some Scene {
        WindowGroup {
            ContentView()
                .tint(.blue)
        }
    }
}

final class PlannerApplicationDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, didReceiveRemoteNotification userInfo: [AnyHashable: Any],
                     fetchCompletionHandler completionHandler: @escaping (UIBackgroundFetchResult) -> Void) {
        NotificationCenter.default.post(name: .plannerCloudRemoteChange, object: nil)
        completionHandler(.noData)
    }
}
