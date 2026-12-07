import SwiftUI

@main
struct SlideClickerApp: App {
    @AppStorage(Lang.key) private var appLanguage = AppLanguage.system.rawValue
    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(\.layoutDirection, Lang.direction)
                .preferredColorScheme(.dark)
        }
    }
}
