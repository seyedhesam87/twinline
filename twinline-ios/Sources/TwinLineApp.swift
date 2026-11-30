import SwiftUI

@main
struct TwinLineApp: App {
    @Environment(\.scenePhase) private var scenePhase

    init() {
        // Create the model right away. When Bluetooth relaunches the app in the background
        // there is no window, but the link still has to come back up.
        _ = AppModel.shared
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(AppModel.shared)
                .environment(AppTheme.shared)
                .onOpenURL { url in
                    // The island's tap target: twinline://open goes to Messages.
                    guard url.scheme == "twinline" else { return }
                    AppModel.shared.refreshNow()
                }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                AppTheme.shared.shielded = false
                AppModel.shared.appBecameActive()
            } else {
                AppTheme.shared.shielded = AppTheme.shared.appLock
                if phase == .background { AppTheme.shared.appWentToBackground() }
                AppModel.shared.appLeftForeground()
            }
        }
    }
}
