import SwiftUI

@main
struct CarEditApp: App {
    @StateObject private var library = LibraryStore()

    var body: some Scene {
        WindowGroup {
            LibraryView()
                .environmentObject(library)
                .tint(Theme.accent)
                .preferredColorScheme(.dark)
        }
    }
}

