import SwiftUI

/// Facet-style root: a floating liquid-glass capsule menu at the bottom
/// with 首页 / 备份 / 关于. The bar hides while a page is pushed inside
/// 首页 so detail screens keep their own bottom actions.
struct RootView: View {
    enum Tab: String, CaseIterable {
        case home, backups, about
        var title: String {
            switch self {
            case .home: return "首页"
            case .backups: return "备份"
            case .about: return "关于"
            }
        }
        var symbol: String {
            switch self {
            case .home: return "house.fill"
            case .backups: return "archivebox.fill"
            case .about: return "info.circle.fill"
            }
        }
    }

    @State private var tab: Tab = .home
    @State private var homeShowsTabBar = true

    var body: some View {
        ZStack(alignment: .bottom) {
            // Keep all three pages alive so switching tabs does not reset
            // the home navigation stack, search text or scroll position.
            LibraryView(tabBarVisible: $homeShowsTabBar)
                .opacity(tab == .home ? 1 : 0)
                .allowsHitTesting(tab == .home)
                .accessibilityHidden(tab != .home)
            BackupsView(isActive: tab == .backups)
                .opacity(tab == .backups ? 1 : 0)
                .allowsHitTesting(tab == .backups)
                .accessibilityHidden(tab != .backups)
            SettingsView()
                .opacity(tab == .about ? 1 : 0)
                .allowsHitTesting(tab == .about)
                .accessibilityHidden(tab != .about)
            if tab != .home || homeShowsTabBar {
                liquidTabBar
                    .padding(.horizontal, 42)
                    .padding(.bottom, 10)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.38, dampingFraction: 0.82), value: tab)
        .animation(.spring(response: 0.38, dampingFraction: 0.82), value: homeShowsTabBar)
    }

    private var liquidTabBar: some View {
        HStack(spacing: 4) {
            ForEach(Tab.allCases, id: \.self) { item in
                Button {
                    tab = item
                } label: {
                    VStack(spacing: 2) {
                        Image(systemName: item.symbol)
                            .font(.system(size: 17, weight: .semibold))
                        Text(item.title)
                            .font(.system(size: 10, weight: .semibold, design: .rounded))
                    }
                    .foregroundStyle(tab == item ? .white : Theme.textSecondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background {
                        if tab == item {
                            Capsule(style: .continuous)
                                .fill(Theme.accentGradient)
                                .shadow(color: Theme.accentDeep.opacity(0.45), radius: 10, y: 4)
                        }
                    }
                    .contentShape(Capsule(style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(5)
        .background {
            Capsule(style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay(
                    Capsule(style: .continuous)
                        .strokeBorder(.white.opacity(0.28), lineWidth: 0.8)
                )
                .shadow(color: .black.opacity(0.22), radius: 22, y: 10)
        }
    }
}
