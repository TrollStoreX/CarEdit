import SwiftUI
import UIKit

@main
struct CarEditApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var library = LibraryStore.shared
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            LibraryView()
                .environmentObject(library)
                .tint(Theme.accent)
                .onChange(of: scenePhase) { phase in
                    // A file shared from another app lands in Documents/Inbox while we are
                    // in the background; pick it up as soon as we come back.
                    if phase == .active { library.importPendingFilesIfNeeded() }
                }
        }
    }
}

/// Handles documents handed over by other apps. SwiftUI's `onOpenURL` is not
/// dependable for document types in sideloaded builds, so the delegate owns this.
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        LibraryStore.shared.importPendingFilesIfNeeded()
        return true
    }

    func application(
        _ app: UIApplication,
        open url: URL,
        options: [UIApplication.OpenURLOptionsKey: Any] = [:]
    ) -> Bool {
        LibraryStore.shared.receive(url)
        return true
    }

    func applicationDidBecomeActive(_ application: UIApplication) {
        LibraryStore.shared.importPendingFilesIfNeeded()
    }
}
