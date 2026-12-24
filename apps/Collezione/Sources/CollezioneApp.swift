import SwiftUI
import BackgroundTasks
import UserNotifications
import CollezioneCore

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: AppModel.backupTaskID, using: nil) { task in
            let work = Task { @MainActor in
                await CloudBackupService.shared.backup(force: false)
                CloudBackupService.scheduleBackgroundRefresh()
                task.setTaskCompleted(success: true)
            }
            task.expirationHandler = { work.cancel() }
        }
        UNUserNotificationCenter.current().delegate = NotificationDelegate.shared
        MainActor.assumeIsolated { _ = AppModel.shared }
        return true
    }
}

@main
struct CollezioneApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var model = AppModel.shared
    @State private var cloud = CloudBackupService.shared
    @State private var enrichment = EnrichmentService.shared
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            ThemedRoot()
                .environment(model)
                .environment(cloud)
                .environment(enrichment)
                .environment(\.locale, Locale(identifier: "it_IT"))
                .onOpenURL { model.handle(url: $0) }
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active: model.setActive(true)
            case .background: model.setActive(false)
            default: break
            }
        }
    }
}

/// Material palette from the chosen seed color and the appearance.
private struct ThemedRoot: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var systemScheme

    private var scheme: ColorScheme {
        switch model.data.settings.appearance {
        case .system: return systemScheme
        case .light: return .light
        case .dark: return .dark
        }
    }

    @ViewBuilder private var root: some View {
        #if DEBUG
        RootView().modifier(DemoCover())
        #else
        RootView()
        #endif
    }

    var body: some View {
        let theme = M3Theme(seed: model.seedColor, dark: scheme == .dark)
        root
            .environment(\.m3, theme)
            .tint(theme.primary)
            .fontDesign(.rounded)
            .preferredColorScheme(model.data.settings.appearance == .system ? nil : scheme)
            .animation(.easeInOut(duration: 0.4), value: model.seedColor)
    }
}
