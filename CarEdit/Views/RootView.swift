import SwiftUI

/// Bottom tab bar: 首页 / 导入 / 关于. On iOS 26+ the system TabView renders
/// the native Liquid Glass tab bar automatically; older systems get
/// the standard tab bar. Both tabs stay alive, so switching back to
/// 首页 keeps its navigation stack, search and scroll position.
struct RootView: View {
    @State private var homePath = NavigationPath()

    var body: some View {
        TabView {
            NavigationStack(path: $homePath) {
                InstalledAppsView(path: $homePath)
            }
                .tabItem {
                    Label(L("首页"), systemImage: "house.fill")
                }

            LibraryView(mode: .importPage)
                .tabItem {
                    Label(L("导入"), systemImage: "square.and.arrow.down")
                }

            AppSettingsView()
                .tabItem {
                    Label(L("设置"), systemImage: "gearshape.fill")
                }

            SettingsView()
                .tabItem {
                    Label(L("关于"), systemImage: "info.circle.fill")
                }
        }
    }
}
