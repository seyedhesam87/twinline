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
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                AppModel.shared.appBecameActive()
            } else {
                AppModel.shared.appLeftForeground()
            }
        }
    }
}
