import SwiftUI
import UniformTypeIdentifiers
import UIKit

/// SwiftUI's `.fileImporter` silently fails to deliver the callback in some
/// self-signed / sideloaded setups (the picker closes, nothing happens).
/// `UIDocumentPickerViewController` with `asCopy: true` is the reliable route:
/// the system copies the chosen file into our temp folder, so no security-scoped
/// bookmark or entitlement is involved at all.
struct DocumentPicker: UIViewControllerRepresentable {
    var allowedExtensions: Set<String> = ["car"]
    var onPick: ([URL]) -> Void
    var onCancel: (() -> Void)? = nil

    func makeCoordinator() -> Coordinator {
        Coordinator(allowedExtensions: allowedExtensions, onPick: onPick, onCancel: onCancel)
    }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.data], asCopy: true)
        picker.allowsMultipleSelection = true
        picker.shouldShowFileExtensions = true
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        private let allowedExtensions: Set<String>
        private let onPick: ([URL]) -> Void
        private let onCancel: (() -> Void)?

        init(allowedExtensions: Set<String> = ["car"],
             onPick: @escaping ([URL]) -> Void,
             onCancel: (() -> Void)?) {
            self.allowedExtensions = allowedExtensions
            self.onPick = onPick
            self.onCancel = onCancel
        }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            let filtered = allowedExtensions.isEmpty
                ? urls
                : urls.filter { allowedExtensions.contains($0.pathExtension.lowercased()) }
            onPick(filtered.isEmpty ? urls : filtered)
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            onCancel?()
        }
    }
}
