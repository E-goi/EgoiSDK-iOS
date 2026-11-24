import EgoiPushKit
import SwiftUI

@main
struct ExampleApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        WindowGroup {
            ContentView(model: appDelegate.model)
                .onOpenURL { url in
                    // Deep links from E-goi actions arrive through the delegate; this handles
                    // the ones the system opens directly (for example when no delegate is set).
                    appDelegate.model.lastDeepLink = url
                }
        }
    }
}
