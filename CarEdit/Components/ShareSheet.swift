import UIKit
import SwiftUI
import UniformTypeIdentifiers

struct ShareItem: Identifiable {
    let id = UUID()
    let url: URL
}

struct ActivityView: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

struct ShareSheet: View {
    let item: ShareItem
    var body: some View {
        ActivityView(items: [item.url])
            .presentationDetents([.medium, .large])
    }
}

/// Presents the system share sheet from the top-most view controller.
/// SwiftUI's `ShareLink` and sheet-based wrappers are unreliable in sideloaded
/// builds, so this goes straight to UIKit.
enum SharePresenter {
    /// Called from anywhere; hops to the main actor and presents from the top-most
    /// view controller, which is what actually works in sideloaded builds.
    static func present(_ url: URL) {
        Task { @MainActor in
            let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            guard let scene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first,
                  let window = scene.keyWindow ?? scene.windows.first,
                  let root = window.rootViewController
            else { return }

            var top: UIViewController = root
            while let presented = top.presentedViewController {
                if presented is UIActivityViewController { return }
                top = presented
            }

            let controller = UIActivityViewController(activityItems: [url], applicationActivities: nil)
            if let popover = controller.popoverPresentationController {
                popover.sourceView = top.view
                popover.sourceRect = CGRect(x: top.view.bounds.midX, y: top.view.bounds.maxY - 40, width: 0, height: 0)
                popover.permittedArrowDirections = []
            }
            top.present(controller, animated: true)
        }
    }
}

extension UTType {
    /// Our own imported type so the document picker can be limited to `.car` files.
    static let carCatalog = UTType(importedAs: "com.trollstorex.caredit.car")
}

// MARK: - Toast

struct ToastView: View {
    let text: String
    var symbol: String = "checkmark.circle.fill"
    var tint: Color = Theme.mint

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(tint)
            Text(text)
                .font(.system(size: 14, weight: .medium, design: .rounded))
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(2)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .glassPanel(cornerRadius: 20)
        .shadow(color: .black.opacity(0.35), radius: 20, y: 10)
        .padding(.horizontal, 24)
    }
}

struct ToastModifier: ViewModifier {
    @Binding var message: String?
    var symbol: String = "checkmark.circle.fill"
    var tint: Color = Theme.mint

    func body(content: Content) -> some View {
        content.overlay(alignment: .bottom) {
            if let message {
                ToastView(text: message, symbol: symbol, tint: tint)
                    .padding(.bottom, 24)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .task(id: message) {
                        try? await Task.sleep(nanoseconds: 2_200_000_000)
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.9)) {
                            self.message = nil
                        }
                    }
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.9), value: message)
    }
}

extension View {
    func toast(_ message: Binding<String?>, symbol: String = "checkmark.circle.fill", tint: Color = Theme.mint) -> some View {
        modifier(ToastModifier(message: message, symbol: symbol, tint: tint))
    }
}
