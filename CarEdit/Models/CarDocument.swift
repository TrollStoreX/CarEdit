import Foundation
import UIKit

struct CarDocument: Identifiable, Hashable {
    let url: URL
    let name: String
    let size: Int64
    let modified: Date

    var id: String { url.path }
    var displayName: String { name }
    var pathExtension: String { url.pathExtension.lowercased() }

    static func make(url: URL) -> CarDocument {
        let values = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
        return CarDocument(
            url: url,
            name: url.deletingPathExtension().lastPathComponent,
            size: Int64(values?.fileSize ?? 0),
            modified: values?.contentModificationDate ?? Date()
        )
    }
}
