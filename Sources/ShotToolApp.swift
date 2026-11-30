import SwiftUI

@main
struct ShotToolApp: App {
    var body: some Scene {
        WindowGroup {
            TabView {
                ContentView()
                    .tabItem { Label("处理", systemImage: "photo.on.rectangle.angled") }
                LogView()
                    .tabItem { Label("日志", systemImage: "doc.text") }
                SettingsView()
                    .tabItem { Label("设置", systemImage: "gearshape.fill") }
            }
        }
    }
}
