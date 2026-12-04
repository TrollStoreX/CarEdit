import SwiftUI
import UIKit

/// A system menu hosted by `UIButton` instead of SwiftUI's `Menu`.
///
/// SwiftUI's `Menu` snapshots its anchor when presenting. If that anchor lives inside a
/// `glassEffect` container the snapshot comes back empty and the row's icon and title
/// disappear while the menu is open. UIKit presents the same native menu without that
/// snapshot, so the glass row stays intact.
struct UIKitMenuButton: UIViewRepresentable {
    let menu: UIMenu
    let systemImage: String
    var tint: UIColor = .secondaryLabel

    func makeUIView(context: Context) -> UIButton {
        let button = UIButton(type: .system)
        button.showsMenuAsPrimaryAction = true
        button.preferredMenuElementOrder = .fixed
        let configuration = UIImage.SymbolConfiguration(pointSize: 15, weight: .semibold)
        button.setPreferredSymbolConfiguration(configuration, forImageIn: .normal)
        button.setImage(UIImage(systemName: systemImage), for: .normal)
        button.tintColor = tint
        button.menu = menu
        button.setContentHuggingPriority(.required, for: .horizontal)
        button.setContentCompressionResistancePriority(.required, for: .horizontal)
        return button
    }

    func updateUIView(_ uiView: UIButton, context: Context) {
        uiView.tintColor = tint
        // Do not swap the menu while it is open: assigning a new UIMenu instance
        // dismisses the one currently on screen.
        if uiView.menu == nil {
            uiView.menu = menu
        }
    }
}
