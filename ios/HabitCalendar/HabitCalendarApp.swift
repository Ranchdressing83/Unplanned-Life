import SwiftUI

@main
struct HabitCalendarApp: App {
    @StateObject private var store = AppStore()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .font(.lifeBody)
                .tint(LifeTheme.tint)
        }
    }
}
