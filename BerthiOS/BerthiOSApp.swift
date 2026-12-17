import SwiftData
import SwiftUI

@main
struct BerthiOSApp: App {
    private let container = Persistence.makeContainer()
    @State private var theme = ThemeStore.shared

    init() {
        // 旧位置的机密按需迁移(KeychainStore.adoptLegacyItem),启动时不扫钥匙串
        _ = CloudSyncMonitor.shared
    }

    var body: some Scene {
        WindowGroup {
            rootView
                .tint(theme.current.accentColor)
                .preferredColorScheme(theme.current.isDark ? .dark : .light)
        }
        .modelContainer(container)
    }

    @ViewBuilder @MainActor
    private var rootView: some View {
        #if DEBUG
        if IOSAcceptanceTest.isEnabled {
            IOSAcceptanceTest.rootView()
        } else {
            HostListView()
        }
        #else
        HostListView()
        #endif
    }
}
