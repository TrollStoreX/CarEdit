import Foundation

/// Localizes a UI string whose key is the Simplified Chinese source text.
/// Missing translations fall back to the key itself (Chinese); unsupported
/// system languages fall back to English via CFBundleDevelopmentRegion.
func L(_ s: String) -> String {
    NSLocalizedString(s, comment: "")
}
