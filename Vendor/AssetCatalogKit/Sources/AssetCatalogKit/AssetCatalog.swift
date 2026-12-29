//
//  AssetCatalogKit
//
//  A trimmed, hardened fork of the asset-catalog parts of Santander
//  (https://github.com/SerenaKit/Santander, MIT) and SantanderWrappers
//  (https://github.com/SerenaKit/SantanderWrappers, MIT).
//  CoreUI private-framework declarations follow the same MIT-licensed headers.
//

import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

import CoreUIBridge

// MARK: - Availability

/// Runtime availability of the private CoreUI surface this kit relies on.
public enum CoreUIKit {
    public static var isAvailable: Bool {
        NSClassFromString("CUICatalog") != nil
            && NSClassFromString("CUIMutableCommonAssetStorage") != nil
            && NSClassFromString("CSIGenerator") != nil
            && NSClassFromString("CSIBitmapWrapper") != nil
    }

    /// (label, available) pairs used by the in-app diagnostics screen.
    public static var diagnostics: [(String, Bool)] {
        let checks: [(String, String)] = [
            ("CUICatalog", "CUICatalog"),
            ("CUIMutableCommonAssetStorage", "CUIMutableCommonAssetStorage"),
            ("CUICommonAssetStorage", "CUICommonAssetStorage"),
            ("CSIGenerator", "CSIGenerator"),
            ("CSIBitmapWrapper", "CSIBitmapWrapper"),
            ("CUIThemeRendition", "CUIThemeRendition"),
            ("CUINamedLookup", "CUINamedLookup"),
            ("CUIRenditionKey", "CUIRenditionKey"),
            ("CUIStructuredThemeStore", "CUIStructuredThemeStore")
        ]
        var out = checks.map { ($0.0, NSClassFromString($0.1) != nil) }
        out.append(("CSIGenerator(canvasSize:sliceCount:layout:)",
                    class_responds(CSIGenerator.self, "initWithCanvasSize:sliceCount:layout:")))
        out.append(("CUIMutableCommonAssetStorage(path:forWriting:)",
                    class_responds(CUIMutableCommonAssetStorage.self, "initWithPath:forWriting:")))
        out.append(("CUICatalog(url:)",
                    class_responds(CUICatalog.self, "initWithURL:error:")))
        out.append(("writeToDisk(compact:)",
                    class_responds(CUIMutableCommonAssetStorage.self, "writeToDiskAndCompact:")))
        return out
    }

    private static func class_responds(_ cls: AnyClass, _ selector: String) -> Bool {
        cls.instancesRespond(to: NSSelectorFromString(selector))
    }
}

// MARK: - Errors

public enum AssetCatalogError: LocalizedError {
    case coreUINotAvailable
    case unableToOpenCatalog(URL)
    case unableToOpenCatalogForWriting(URL)
    case unableToWriteCatalog(URL)
    case itemNotFoundInStorage
    case failedToBuildRendition(String)
    case failedToEncodeImage(String)
    /// The .car's KEYFORMAT has no appearance slot, so appearance variants cannot exist in it.
    case appearanceSlotUnavailable(String)
    /// The CoreUI runtime on this device has no APPEARANCEKEYS setter.
    case appearanceRegistrationUnavailable
    /// The rendition cannot carry an appearance variant (not an image / icon).
    case notAnImageRendition

    public var errorDescription: String? {
        switch self {
        case .coreUINotAvailable:
            return "此设备上的 CoreUI 私有接口不可用"
        case .unableToOpenCatalog(let url):
            return "无法打开资源目录 \(url.lastPathComponent)"
        case .unableToOpenCatalogForWriting(let url):
            return "无法以写入方式打开 \(url.lastPathComponent)"
        case .unableToWriteCatalog(let url):
            return "无法写回 \(url.lastPathComponent)"
        case .itemNotFoundInStorage:
            return "在文件里找不到这个资源"
        case .failedToBuildRendition(let detail):
            return "生成资源失败：\(detail)"
        case .failedToEncodeImage(let detail):
            return "图片编码失败：\(detail)"
        case .appearanceSlotUnavailable(let detail):
            return "无法写入外观槽位（\(detail)）"
        case .appearanceRegistrationUnavailable:
            return "当前系统 CoreUI 不支持写入 APPEARANCEKEYS"
        case .notAnImageRendition:
            return "只有图片 / 图标资源可以添加外观变体"
        }
    }
}

public struct StringError: LocalizedError {
    public let message: String
    public init(_ message: String) { self.message = message }
    public var errorDescription: String? { message }
}

// MARK: - Rendition

/// One rendition (image / icon / colour / PDF / raw blob) inside a `.car` file.
public final class Rendition {
    let cuiRend: CUIThemeRendition
    let namedLookup: CUINamedLookup
    public let type: RenditionType
    public let name: String
    /// The asset name this rendition is stored under (for an AppIcon family this is
    /// "AppIcon" for every size / idiom / appearance variant, while `name` may be the
    /// per-file rendition name such as "AppIcon60x60@2x.png").
    public var assetName: String { namedLookup.name }
    public let identity: String
    /// The .car this rendition was read from (set while loading a catalog).
    public internal(set) var catalogFileURL: URL?

    private var cachedImage: CGImage?
    private var didAttemptImage = false

    public init(_ namedLookup: CUINamedLookup, catalogFileURL: URL? = nil) {
        let kind = RenditionType(namedLookup: namedLookup)
        let rendition = namedLookup.rendition
        self.catalogFileURL = catalogFileURL
        self.cuiRend = rendition
        self.namedLookup = namedLookup
        self.type = kind

        // Icons often expose an empty rendition name; fall back to the lookup name so
        // the row is still searchable (e.g. WeChat's AppIcon_1024.png).
        let preferred = kind == .icon ? rendition.name() : namedLookup.name
        self.name = preferred.isEmpty ? namedLookup.name : preferred

        let key = namedLookup.key
        let element = key.themeElement
        let part = key.themePart
        let scale = Int(rendition.scale() * 100)
        let keyString = "\(namedLookup.name)|\(element)|\(part)|\(scale)|\(kind.rawValue)"
        self.storageKey = keyString

        // `identity` must be unique per rendition: an AppIcon family shares name,
        // element, part and scale and only differs by idiom / subtype / appearance.
        // Colliding ids make ForEach drop rows, which is why some icons never showed up.
        self.identity = [
            keyString,
            String(key.themeIdiom),
            String(key.themeSubtype),
            String(key.themeAppearance),
            String(key.themeSize),
            String(key.themeValue),
            String(UInt(bitPattern: ObjectIdentifier(namedLookup).hashValue))
        ].joined(separator: "#")
    }

    /// Human readable rendition key shown in the details screen.
    public let storageKey: String

    /// Matches the query against every name this rendition is known by.
    public func matches(_ query: String) -> Bool {
        guard !query.isEmpty else { return true }
        if name.localizedCaseInsensitiveContains(query) { return true }
        if namedLookup.name.localizedCaseInsensitiveContains(query) { return true }
        if cuiRend.name().localizedCaseInsensitiveContains(query) { return true }
        return false
    }

    /// Decoded image, or nil for non-image renditions. Result is cached per rendition.
    public var image: CGImage? {
        if didAttemptImage { return cachedImage }
        didAttemptImage = true
        cachedImage = Self.decodeImage(cuiRend, type: type)
        return cachedImage
    }

    private static func decodeImage(_ rendition: CUIThemeRendition, type: RenditionType) -> CGImage? {
        if let image = rendition.uncroppedImage()?.takeUnretainedValue() {
            return image
        }
        switch type {
        case .pdf:
            return rendition.createImageFromPDFRendition(withScale: 2)?.takeUnretainedValue()
        default:
            return nil
        }
    }

    public var pixelSize: CGSize {
        if let image { return CGSize(width: image.width, height: image.height) }
        let size = cuiRend.unslicedSize()
        let scale = max(cuiRend.scale(), 1)
        return CGSize(width: size.width * scale, height: size.height * scale)
    }

    public var pointSize: CGSize { cuiRend.unslicedSize() }

    public var scaleDescription: String {
        let scale = cuiRend.scale()
        return scale == floor(scale) ? "\(Int(scale))x" : String(format: "%.1fx", scale)
    }

    public var byteSize: Int {
        let data: Data? = cuiRend.srcData
        return data?.count ?? 0
    }

    /// Raw colour for colour renditions.
    public var color: CGColor? {
        cuiRend.cgColor()?.takeUnretainedValue()
    }

    /// Raw payload (PDF / SVG / arbitrary data renditions).
    public var rawData: Data? {
        let data: Data? = cuiRend.srcData
        return data
    }

    /// Sensible file extension when exporting the raw payload.
    public var preferredFileExtension: String {
        switch type {
        case .pdf: return "pdf"
        case .svg: return "svg"
        case .rawData: return "dat"
        case .color: return "txt"
        default: return "bin"
        }
    }

    public var idiom: String {
        RenditionIdiom(namedLookup.key)?.description ?? "通用"
    }

    /// Identifies the icon "slot" a rendition occupies — asset name + element / part /
    /// scale / idiom / subtype / dimensions — but not its appearance, so an appearance
    /// variant can be matched back to the exact size / idiom it belongs to.
    public var slotSignature: String {
        let key = namedLookup.key
        return [
            assetName,
            String(key.themeElement),
            String(key.themePart),
            String(key.themeScale),
            String(key.themeIdiom),
            String(key.themeSubtype),
            String(key.themeDimension1),
            String(key.themeDimension2),
            String(Int(cuiRend.scale() * 100))
        ].joined(separator: "|")
    }

    public var appearance: String {
        RenditionAppearance(namedLookup.key)?.description ?? "任意"
    }

    /// Raw numeric appearance slot of the rendition key (0 = Any, 1 = Dark, …).
    public var appearanceID: Int { Int(namedLookup.key.themeAppearance) }

    public var gamut: String {
        guard let g = RenditionGamut(namedLookup.key) else { return "sRGB" }
        return g.description
    }

    public var element: Int { Int(namedLookup.key.themeElement) }
    public var part: Int { Int(namedLookup.key.themePart) }

    public var isEditable: Bool { type.isEditable }

    /// Internal-link renditions point at a shared canvas instead of
    /// carrying their own pixels.
    public var isInternalLink: Bool { cuiRend.isInternalLink() }

    public var representation: Representation? { Representation(self) }

    public enum Representation {
        case color(CGColor)
        case image(CGImage)
        case rawData(Data)

        public init?(_ rendition: Rendition) {
            if let color = rendition.cuiRend.cgColor()?.takeUnretainedValue() {
                self = .color(color)
                return
            }
            if let image = rendition.image {
                self = .image(image)
                return
            }
            let data: Data? = rendition.cuiRend.data()
            if let data {
                self = .rawData(data)
                return
            }
            return nil
        }
    }
}

public enum RenditionIdiom: CustomStringConvertible {
    case universal, iphone, ipad, tv, watch, carPlay, macCatalyst, marketing

    public init?(_ key: CUIRenditionKey) {
        if key.themeSubtype == 32401 { self = .macCatalyst; return }
        switch key.themeIdiom {
        case 0: self = .universal
        case 1: self = .iphone
        case 2: self = .ipad
        case 3: self = .tv
        case 4: self = .carPlay
        case 5: self = .watch
        case 6: self = .marketing
        default: return nil
        }
    }

    public var description: String {
        switch self {
        case .universal: return "通用"
        case .iphone: return "iPhone"
        case .ipad: return "iPad"
        case .tv: return "Apple TV"
        case .watch: return "Apple Watch"
        case .carPlay: return "CarPlay"
        case .macCatalyst: return "Mac Catalyst"
        case .marketing: return "营销图"
        }
    }
}

public enum RenditionAppearance: CustomStringConvertible {
    case any, dark, highContrast, highContrastDark, light, highContrastLight

    public init?(_ key: CUIRenditionKey) {
        switch key.themeAppearance {
        case 0: self = .any
        case 1: self = .dark
        case 2: self = .highContrast
        case 3: self = .highContrastDark
        case 4: self = .light
        case 5: self = .highContrastLight
        default: return nil
        }
    }

    public var description: String {
        switch self {
        case .any: return "任意"
        case .dark: return "深色"
        case .highContrast: return "高对比度"
        case .highContrastDark: return "深色 · 高对比度"
        case .light: return "浅色"
        case .highContrastLight: return "浅色 · 高对比度"
        }
    }
}

public enum RenditionGamut: CustomStringConvertible {
    case sRGB, p3

    public init?(_ key: CUIRenditionKey) {
        switch key.themeDisplayGamut {
        case 0: self = .sRGB
        case 1: self = .p3
        default: return nil
        }
    }

    public var description: String {
        switch self {
        case .sRGB: return "sRGB"
        case .p3: return "Display P3"
        }
    }
}

// MARK: - Rendition type

public enum RenditionType: Int, CaseIterable, Hashable, Codable {
    case image, icon, imageSet, multiSizeImageSet
    case pdf, color, svg, rawData, unknown

    public init(namedLookup: CUINamedLookup) {
        let className = NSStringFromClass(namedLookup.rendition.classForCoder)
        switch className {
        case "_CUIRawPixelRendition":
            self = .image
        case "_CUIThemePixelRendition", "_CUIInternalLinkRendition":
            let key = namedLookup.key
            switch key.themeElement {
            case 85 where key.themePart == 220:
                self = .icon
            case 9:
                self = .imageSet
            default:
                self = .image
            }
        case "_CUIThemePDFRendition":
            self = .pdf
        case "_CUIThemeColorRendition":
            self = .color
        case "_CUIThemeSVGRendition":
            self = .svg
        case "_CUIThemeMultisizeImageSetRendition":
            self = .multiSizeImageSet
        case "_CUIRawDataRendition":
            self = .rawData
        default:
            self = .unknown
        }
    }

    public var title: String {
        switch self {
        case .image: return "图片"
        case .icon: return "图标"
        case .imageSet: return "图片集"
        case .multiSizeImageSet: return "多尺寸图片集"
        case .pdf: return "PDF"
        case .color: return "颜色"
        case .svg: return "SVG 矢量图"
        case .rawData: return "原始数据"
        case .unknown: return "其他"
        }
    }

    public var symbolName: String {
        switch self {
        case .image: return "photo"
        case .icon: return "app.badge"
        case .imageSet: return "square.grid.2x2"
        case .multiSizeImageSet: return "square.grid.3x3"
        case .pdf: return "doc.richtext"
        case .color: return "paintpalette"
        case .svg: return "scribble.variable"
        case .rawData: return "shippingbox"
        case .unknown: return "questionmark.square.dashed"
        }
    }

    /// Types we can rewrite inside the .car.
    public var isEditable: Bool {
        switch self {
        case .image, .icon: return true
        default: return false
        }
    }
}

// MARK: - Catalog

public struct CatalogSection {
    public let type: RenditionType
    public let items: [Rendition]

    public init(type: RenditionType, items: [Rendition]) {
        self.type = type
        self.items = items
    }
}

public final class AssetCatalog {
    public let fileURL: URL
    let cuiCatalog: CUICatalog
    public let sections: [CatalogSection]
    public let allRenditions: [Rendition]

    public init(fileURL: URL) throws {
        guard CoreUIKit.isAvailable else { throw AssetCatalogError.coreUINotAvailable }
        self.fileURL = fileURL
        do {
            self.cuiCatalog = try CUICatalog(url: fileURL)
        } catch {
            throw AssetCatalogError.unableToOpenCatalog(fileURL)
        }
        self.sections = cuiCatalog.renditionSections(fileURL: fileURL)
        self.allRenditions = sections.flatMap(\.items)
    }

    public var amountPerType: [(RenditionType, Int)] {
        sections.map { ($0.type, $0.items.count) }
    }

    /// Writes every image rendition of the catalog into `directory` as PNG.
    @discardableResult
    public func extractAll(to directory: URL, progress: ((Int, Int) -> Void)? = nil) throws -> Int {
        let images = allRenditions.filter { $0.type == .image || $0.type == .icon }
        var written = 0
        var index = 0
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        for rendition in images {
            index += 1
            progress?(index, images.count)
            guard let cgImage = rendition.image else { continue }
            var filename = rendition.name.replacingOccurrences(of: "/", with: "_")
            if filename.isEmpty { filename = "rendition-\(index)" }
            let url = uniqueURL(in: directory, name: filename, ext: "png")
            guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
                continue
            }
            CGImageDestinationAddImage(dest, cgImage, nil)
            if CGImageDestinationFinalize(dest) { written += 1 }
        }
        return written
    }

    private func uniqueURL(in directory: URL, name: String, ext: String) -> URL {
        var candidate = directory.appendingPathComponent(name).appendingPathExtension(ext)
        var counter = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = directory.appendingPathComponent("\(name)-\(counter)").appendingPathExtension(ext)
            counter += 1
        }
        return candidate
    }
}

// MARK: - Editing

public extension AssetCatalog {
    /// Replaces an image/icon rendition with a new image, writing back to `destinationURL`.
    func replace(_ rendition: Rendition, with newImage: CGImage, at destinationURL: URL) throws {
        let keyStore = try mutableStorage(for: destinationURL)
        let themeStore = cuiCatalog.themeStore
        guard let originalKey = rendition.renditionKeyList() else {
            throw AssetCatalogError.itemNotFoundInStorage
        }
        let optionalKeyData: Data? = themeStore.convertRenditionKey(toKeyData: originalKey)
        guard let keyData = optionalKeyData else {
            throw AssetCatalogError.itemNotFoundInStorage
        }
        try Self.writeImageRendition(rendition, image: newImage, carKey: keyData, themeStore: themeStore, into: keyStore)
        guard keyStore.writeToDisk(compact: true) else {
            throw AssetCatalogError.unableToWriteCatalog(destinationURL)
        }
    }

    /// Replaces every base (non-appearance) pixel rendition of `rendition`'s icon
    /// asset — same asset name, type icon, part 220, no dark / tinted override —
    /// with `newImage`, writing the catalog once. Returns how many renditions
    /// were rewritten. Used for the home-screen "亮色" icon, which iOS renders
    /// from the 1024 store entries.
    @discardableResult
    func replaceBaseIcon(of rendition: Rendition, iconName: String? = nil, image newImage: CGImage,
                         at destinationURL: URL) throws -> Int {
        let registry = registeredAppearances
        let darkID = registry["UIAppearanceDark"].map { Int($0) } ?? (registry.isEmpty ? 2 : -1)
        // Facet-aligned scope (verified on device by the user): every icon
        // rendition (themeElement 85 / part 220) that is not the dark
        // variant gets the new light image — tinted entries, alternate
        // icons and other icon names included. Replacing only the primary
        // family's light entries left originals behind for IconServices
        // to fall back to: the new icon flashed after respring, then the
        // default returned. The dark variant keeps its own slot; the
        // original backup restores alternates/tinted diversity.
        var targets = allRenditions.filter {
            $0.type == .icon && $0.part == 220 && $0.appearanceID != darkID
        }
        guard !targets.isEmpty else {
            throw AssetCatalogError.failedToBuildRendition(
                "重编 Assets.car 失败：没有可替换的图标 rendition（图标可能不在这个 .car 里）")
        }
        // Internal links resolve to a shared pixel rendition; replacing
        // that pixel updates every link. Only convert links into
        // standalone renditions when the family has no pixel target.
        let pixelTargets = targets.filter { !$0.isInternalLink }
        if !pixelTargets.isEmpty { targets = pixelTargets }
        let keyStore = try mutableStorage(for: destinationURL)
        let themeStore = cuiCatalog.themeStore
        for target in targets {
            guard let originalKey = target.renditionKeyList() else {
                throw AssetCatalogError.itemNotFoundInStorage
            }
            let optionalKeyData: Data? = themeStore.convertRenditionKey(toKeyData: originalKey)
            guard let keyData = optionalKeyData else {
                throw AssetCatalogError.itemNotFoundInStorage
            }
            try Self.writeImageRendition(target, image: newImage, carKey: keyData, themeStore: themeStore, into: keyStore)
        }
        // iOS 26 layered (Liquid Glass) icons render from an icon stack,
        // not the flat renditions just replaced. Removing the stack and
        // its layers makes the system fall back to the flat icon.
        Self.flattenLayeredIcon(in: keyStore, themeStore: themeStore,
                                bases: [iconName, rendition.assetName].compactMap { $0 })
        guard keyStore.writeToDisk(compact: true) else {
            throw AssetCatalogError.unableToWriteCatalog(destinationURL)
        }
        return targets.count
    }

    /// Whether this catalog carries an iOS 26 layered icon stack for
    /// `iconName` (layout 1019 iconstack / `<icon>_Assets/*` layers).
    func hasLayeredIcon(iconName: String) -> Bool {
        guard let storage = CUICommonAssetStorage(path: fileURL.path, forWriting: false) else {
            return false
        }
        return !Self.layeredIconEntries(in: storage, bases: [iconName]).isEmpty
    }

    /// CSI header scan for layered-icon entries. Returns the raw key
    /// lists (as key data when a theme store is given) plus entry names.
    private static func layeredIconEntries(
        in storage: CUICommonAssetStorage,
        bases: [String]
    ) -> [(keyList: UnsafeMutablePointer<renditionkeytoken>, name: String)] {
        var found: [(UnsafeMutablePointer<renditionkeytoken>, String)] = []
        storage.enumerateKeysAndObjects { keyList, csiData in
            guard csiData.count >= 168 else { return }
            let bytes = [UInt8](csiData.prefix(168))
            // CSI magic "ISTC", layout u16 at 36, name (128 bytes) at 40.
            guard bytes[0] == 0x49, bytes[1] == 0x53, bytes[2] == 0x54, bytes[3] == 0x43 else { return }
            let layout = UInt16(bytes[36]) | (UInt16(bytes[37]) << 8)
            let nameBytes = bytes[40..<168].prefix { $0 != 0 }
            let name = String(bytes: nameBytes, encoding: .utf8) ?? ""
            let isStack = layout == 1019 && bases.contains { name.hasPrefix($0) }
            let isLayer = bases.contains {
                name.hasPrefix("\($0)_Assets/") || name.hasPrefix("\($0).iconstack")
            }
            if isStack || isLayer {
                found.append((keyList, name))
            }
        }
        return found
    }

    @discardableResult
    private static func flattenLayeredIcon(
        in storage: CUIMutableCommonAssetStorage,
        themeStore: CUIStructuredThemeStore,
        bases: [String]
    ) -> Int {
        let entries = layeredIconEntries(in: storage, bases: bases)
        var removed = 0
        for entry in entries {
            if let keyData: Data = themeStore.convertRenditionKey(toKeyData: UnsafePointer(entry.keyList)) {
                storage.removeAsset(forKey: keyData)
                removed += 1
            }
        }
        return removed
    }

    /// Whether `candidate` is one of the pixel renditions of the same icon
    /// family as `rendition`. Catalogs do not always store every size under
    /// one asset name: sizes may live under "AppIcon60x60", "AppIcon76x76",
    /// "AppIcon_1024" and so on, while CFBundleIconName is just "AppIcon".
    /// Matching only the exact asset name rewrites the 1024 entry and leaves
    /// the sizes the home screen actually uses untouched. A boundary check
    /// keeps alternate icons ("AppIconAlternate1") out of the family.
    static func isIconFamily(_ candidate: Rendition, of rendition: Rendition,
                             iconName: String?) -> Bool {
        guard candidate.type == .icon, candidate.part == 220 else { return false }
        var bases = [rendition.assetName]
        if let iconName, !iconName.isEmpty, !bases.contains(iconName) {
            bases.append(iconName)
        }
        for base in bases where !base.isEmpty {
            if candidate.assetName == base { return true }
            if hasFamilyPrefix(candidate.assetName, base: base) { return true }
            if hasFamilyPrefix(candidate.name, base: base) { return true }
        }
        return false
    }

    /// "AppIcon60x60" / "AppIcon_1024.png" belong to "AppIcon";
    /// "AppIconAlternate1" does not.
    static func hasFamilyPrefix(_ name: String, base: String) -> Bool {
        guard name.hasPrefix(base), name.count > base.count else { return false }
        let next = name[name.index(name.startIndex, offsetBy: base.count)]
        return next.isNumber || next == "_" || next == "-" || next == "." || next == "@"
    }

    /// Removes a rendition, writing back to `destinationURL`.
    func remove(_ rendition: Rendition, at destinationURL: URL) throws {
        let keyStore = try mutableStorage(for: destinationURL)
        let themeStore = cuiCatalog.themeStore
        guard let originalKey = rendition.renditionKeyList() else {
            throw AssetCatalogError.itemNotFoundInStorage
        }
        let optionalKeyData: Data? = themeStore.convertRenditionKey(toKeyData: originalKey)
        guard let keyData = optionalKeyData else {
            throw AssetCatalogError.itemNotFoundInStorage
        }
        keyStore.removeAsset(forKey: keyData)
        guard keyStore.writeToDisk(compact: true) else {
            throw AssetCatalogError.unableToWriteCatalog(destinationURL)
        }
    }

    private func mutableStorage(for url: URL) throws -> CUIMutableCommonAssetStorage {
        guard let storage = CUIMutableCommonAssetStorage(path: url.path, forWriting: true) else {
            throw AssetCatalogError.unableToOpenCatalogForWriting(url)
        }
        return storage
    }

    private static func writeImageRendition(
        _ item: Rendition,
        image newImage: CGImage,
        carKey: Data,
        themeStore: CUIStructuredThemeStore,
        into storage: CUIMutableCommonAssetStorage
    ) throws {
        let csi = try makeImageCSI(item, image: newImage, themeStore: themeStore, storage: storage)
        guard storage.setAsset(csi, forKey: carKey) else {
            throw AssetCatalogError.unableToWriteCatalog(item.catalogFileURL ?? URL(fileURLWithPath: "/unknown.car"))
        }
    }

    /// Builds the CSI payload for `item` with new pixels.
    ///
    /// Internal-link renditions (most AppIcon sizes point at one shared
    /// canvas) must NOT be written back as that shared canvas: storing the
    /// whole linked image — old icon with the new one drawn into one small
    /// destination rect — under the link's own key makes every size render
    /// as a scrambled old-icon-with-inset. Instead the link is converted
    /// into a standalone pixel rendition sized for its own slot, with the
    /// new image filling the canvas. Layout/colour metadata is borrowed
    /// from the linked pixel rendition, name/scale from the slot itself.
    private static func makeImageCSI(
        _ item: Rendition,
        image newImage: CGImage,
        themeStore: CUIStructuredThemeStore,
        storage: CUIMutableCommonAssetStorage
    ) throws -> Data {
        let slot = item.cuiRend
        let isInternalLink: Bool = slot.isInternalLink()
        let linkRect: CGRect = slot._destinationFrame()

        // Metadata donor: the linked pixel rendition for links (its layout
        // is a real pixel layout), the rendition itself otherwise.
        var donor = slot
        if isInternalLink,
           let linkedTokens = slot.linkingToRendition()?.keyList(),
           let linkedKeyData: Data = themeStore.convertRenditionKey(toKeyData: linkedTokens) {
            let data = storage.asset(forKey: linkedKeyData)
            if CUIThemeRendition.instancesRespond(to: NSSelectorFromString("initWithCSIData:forKey:version:")) {
                if let rebuilt = CUIThemeRendition(csiData: data, forKey: linkedTokens, version: 0) {
                    donor = rebuilt
                }
            } else {
                donor = CUIThemeRendition(csiData: data, forKey: linkedTokens)
            }
        }

        let canvasSize: CGSize
        if isInternalLink {
            // The destination rect is this slot's area of the shared canvas;
            // its size is the slot's pixel size. Fall back to the decoded
            // image / unsliced size when the rect is degenerate. Even if the
            // rect turns out to be the full shared canvas, a full-canvas
            // standalone rendition still renders correctly, just larger.
            if linkRect.width > 0, linkRect.height > 0 {
                canvasSize = linkRect.size
            } else if let image = item.image {
                canvasSize = CGSize(width: image.width, height: image.height)
            } else {
                canvasSize = slot.unslicedSize()
            }
        } else {
            canvasSize = donor.unslicedSize()
        }
        guard canvasSize.width > 0, canvasSize.height > 0 else {
            throw AssetCatalogError.failedToBuildRendition("资源尺寸为 0")
        }
        let renditionLayout = donor.type == 0
            ? Int16(truncatingIfNeeded: donor.subtype)
            : Int16(truncatingIfNeeded: donor.type)

        guard let generator = CSIGenerator(canvasSize: canvasSize, sliceCount: 1, layout: renditionLayout) else {
            throw AssetCatalogError.failedToBuildRendition("CSIGenerator 初始化失败")
        }
        guard let wrapper = CSIBitmapWrapper(pixelWidth: UInt32(canvasSize.width.rounded()),
                                            pixelHeight: UInt32(canvasSize.height.rounded())) else {
            throw AssetCatalogError.failedToBuildRendition("CSIBitmapWrapper 初始化失败")
        }
        guard let contextPointer = wrapper.bitmapContext() else {
            throw AssetCatalogError.failedToBuildRendition("无法取得位图上下文")
        }

        let context = Unmanaged<CGContext>.fromOpaque(UnsafeRawPointer(contextPointer)).takeUnretainedValue()
        context.interpolationQuality = .high
        context.draw(newImage, in: CGRect(origin: .zero, size: canvasSize))

        generator.addBitmap(wrapper)
        if isInternalLink {
            generator.addSliceRect(CGRect(origin: .zero, size: canvasSize))
        } else {
            generator.addSliceRect(donor._destinationFrame())
        }
        generator.prepareToEdit(forRendition: donor)
        if isInternalLink {
            // The slot's own identity, not the shared canvas's.
            let slotName = slot.name()
            if !slotName.isEmpty { generator.name = slotName }
            let slotScale = slot.scale()
            if slotScale > 0 { generator.scaleFactor = UInt32(slotScale.rounded()) }
        }

        guard let csi = generator.csiRepresentation(withCompression: true) else {
            throw AssetCatalogError.failedToBuildRendition("CSI 数据生成失败")
        }
        return csi
    }

}

// MARK: - Appearance variants (iOS 18 home-screen dark / tinted icons)

/// One of the extra appearance slots an icon can fill on iOS 18+: the home screen's
/// 「深色」(dark) and 「着色」(tinted) icon modes.
///
/// In a compiled `.car` an appearance variant is not a new asset — it is the *same*
/// asset name and rendition key, with only the appearance token changed, plus a row
/// in the `APPEARANCEKEYS` tree that maps the runtime's appearance name to the numeric
/// id used in that token. `actool` only writes rows for appearances a catalog uses, so
/// a catalog compiled before iOS 18 has neither the dark/tinted renditions nor their rows.
public struct AppearanceVariant: Hashable {
    /// Value written into the appearance slot of the rendition key.
    public let id: UInt16
    /// Exact row name the runtime looks up in `APPEARANCEKEYS`.
    public let name: String
    public let title: String

    public init(id: UInt16, name: String, title: String) {
        self.id = id
        self.name = name
        self.title = title
    }

    /// 主屏幕「深色」：UIAppearanceDark。外观编号约定 any=0、dark=2
    /// （Facet 真机验证）；注册成 1 会与亮色外观槽位冲突，深色条目
    /// 写进去系统也不读。
    public static let dark = AppearanceVariant(id: 2, name: "UIAppearanceDark", title: "深色")
    /// 主屏幕「着色」：IconServices 的 ISAppearanceTintable（编号由资源目录自行分配）。
    public static let tinted = AppearanceVariant(id: 6, name: "ISAppearanceTintable", title: "着色")

    public static let all: [AppearanceVariant] = [.dark, .tinted]
}

public extension AssetCatalog {
    /// `APPEARANCEKEYS` rows present in this catalog: appearance name → numeric id.
    var registeredAppearances: [String: UInt16] {
        let theme = cuiCatalog.themeStore
        guard let storage = Self.ocCall(theme, "store") as? CUICommonAssetStorage else { return [:] }
        return Self.appearanceMap(Self.ocCall(storage, "appearances"))
    }

    /// Whether this catalog already stores `variant` for the same icon slot as `rendition`
    /// (same asset / idiom / size / scale, only the appearance differs).
    func hasAppearanceVariant(_ variant: AppearanceVariant, of rendition: Rendition) -> Bool {
        let target = Int(registeredAppearances[variant.name] ?? variant.id)
        return allRenditions.contains {
            $0.slotSignature == rendition.slotSignature && $0.appearanceID == target
        }
    }

    /// Creates (or overwrites) an appearance variant of `rendition` — the iOS 18
    /// dark / tinted home-screen icon — and writes the catalog back to `destinationURL`.
    ///
    /// Every rendition key token of the source is cloned; only the appearance slot is
    /// replaced. The pixels use the source rendition's canvas size and layout, so the
    /// system picks the variant up as a drop-in replacement for the same icon size.
    func addAppearanceVariant(
        of rendition: Rendition,
        variant: AppearanceVariant,
        image newImage: CGImage,
        at destinationURL: URL
    ) throws {
        try addAppearanceVariant(to: [rendition], variant: variant, image: newImage, at: destinationURL)
    }

    /// Adds `variant` to every pixel-carrying icon rendition of `rendition`'s asset
    /// (all idioms / sizes — every part-220 entry sharing the asset name), writing the
    /// catalog once. Returns how many renditions were written.
    @discardableResult
    func addAppearanceVariantToAsset(
        of rendition: Rendition,
        iconName: String? = nil,
        variant: AppearanceVariant,
        image newImage: CGImage,
        at destinationURL: URL
    ) throws -> Int {
        // Base renditions only: cloning an existing dark/tinted rendition
        // would write the variant key twice, last writer wins.
        let registry = registeredAppearances
        let darkID = registry["UIAppearanceDark"].map { Int($0) } ?? (registry.isEmpty ? 2 : -1)
        let tintedID = registry["ISAppearanceTintable"].map { Int($0) } ?? -1
        let variantID = variant.name == "UIAppearanceDark" ? darkID : tintedID
        let allIcons = allRenditions.filter { $0.type == .icon && $0.part == 220 }
        let existingVariant = allIcons.filter { $0.appearanceID == variantID && variantID >= 0 }
        var targets: [Rendition]
        if !existingVariant.isEmpty {
            // Replace every existing variant rendition in place.
            targets = existingVariant
            let pixelTargets = targets.filter { !$0.isInternalLink }
            if !pixelTargets.isEmpty { targets = pixelTargets }
            // addAppearanceVariant clones keys and swaps the appearance
            // slot to the same id, i.e. overwrites these entries.
        } else {
            // No variant yet: clone every non-variant icon rendition
            // (all names/alternates) into the variant slot.
            targets = allIcons.filter {
                $0.appearanceID != darkID && $0.appearanceID != tintedID
            }
            if targets.isEmpty {
                targets = allRenditions.filter {
                    Self.isIconFamily($0, of: rendition, iconName: iconName)
                        && $0.appearanceID != darkID && $0.appearanceID != tintedID
                }
            }
            if targets.isEmpty { targets = [rendition] }
            let pixelTargets = targets.filter { !$0.isInternalLink }
            if !pixelTargets.isEmpty { targets = pixelTargets }
        }
        try addAppearanceVariant(to: targets, variant: variant, image: newImage, at: destinationURL,
                                 flattenBases: [iconName, rendition.assetName].compactMap { $0 })
        return targets.count
    }

    private func addAppearanceVariant(
        to renditions: [Rendition],
        variant: AppearanceVariant,
        image newImage: CGImage,
        at destinationURL: URL,
        flattenBases: [String] = []
    ) throws {
        guard !renditions.isEmpty else { throw AssetCatalogError.itemNotFoundInStorage }
        for rendition in renditions {
            guard rendition.type == .image || rendition.type == .icon else {
                throw AssetCatalogError.notAnImageRendition
            }
        }
        let keyStore = try mutableStorage(for: destinationURL)
        let themeStore = cuiCatalog.themeStore

        // 1. APPEARANCEKEYS: reuse the id if this catalog already knows the name,
        //    otherwise register the row (the runtime resolves appearance by name).
        var registry = Self.appearanceMap(Self.ocCall(keyStore, "appearances"))
        if registry.isEmpty { registry = registeredAppearances }
        let resolvedID: UInt16
        if let known = registry[variant.name],
           !(variant.name == "UIAppearanceDark" && known == 1) {
            resolvedID = known
        } else {
            // Also migrates a UIAppearanceDark row wrongly registered as
            // 1 by older CarEdit versions to the dark=2 convention; the
            // old appearance-1 entries are orphaned and replaced below.
            let used = Set(registry.values)
            var candidate = max(variant.id, 1)
            while used.contains(candidate) { candidate = candidate &+ 1 }
            guard keyStore.responds(to: NSSelectorFromString("setAppearanceIdentifier:forName:")) else {
                throw AssetCatalogError.appearanceRegistrationUnavailable
            }
            keyStore.setAppearanceIdentifier(candidate, forName: variant.name)
            resolvedID = candidate
        }

        // 2. For every target: clone its rendition key, swap only the appearance slot,
        //    rebuild the CSI with that rendition's canvas, and store it.
        let keyFormatAttrs = Self.keyFormatAttributes(of: keyStore)
        for rendition in renditions {
            guard let originalKey = rendition.renditionKeyList() else {
                throw AssetCatalogError.itemNotFoundInStorage
            }
            guard let baseKeyData: Data = themeStore.convertRenditionKey(toKeyData: originalKey) else {
                throw AssetCatalogError.itemNotFoundInStorage
            }

            // A) CoreUI's own key packing: clone the token list and swap the appearance.
            var packed: Data?
            if let variantKey = CUIRenditionKey(keyList: originalKey) {
                variantKey.themeAppearance = Int64(resolvedID)
                if let variantKeyList = variantKey.keyList(),
                   let data: Data = themeStore.convertRenditionKey(toKeyData: variantKeyList),
                   data != baseKeyData {
                    packed = data
                }
            }
            // B) Fallback: some catalogs' in-memory key lists omit the zero-valued
            //    appearance token, so the setter is a no-op. Patch the packed key
            //    directly — packed keys are one little-endian u16 per KEYFORMAT
            //    attribute, so the appearance slot is a 2-byte edit.
            if packed == nil {
                packed = Self.patchingAppearance(
                    in: baseKeyData,
                    to: resolvedID,
                    attributes: keyFormatAttrs,
                    current: UInt16(truncatingIfNeeded: rendition.appearanceID)
                )
            }
            guard let variantKeyData = packed else {
                let hex = baseKeyData.map { String(format: "%02x", $0) }.joined()
                throw AssetCatalogError.appearanceSlotUnavailable("key=\(hex) attrs=\(keyFormatAttrs.map(String.init).joined(separator: ","))")
            }

            let csi = try Self.makeImageCSI(rendition, image: newImage, themeStore: themeStore, storage: keyStore)
            guard keyStore.setAsset(csi, forKey: variantKeyData) else {
                throw AssetCatalogError.unableToWriteCatalog(destinationURL)
            }
        }

        // 3. Flatten any layered icon stack so the flat variant is used,
        //    then flush once.
        if !flattenBases.isEmpty {
            Self.flattenLayeredIcon(in: keyStore, themeStore: themeStore, bases: flattenBases)
        }
        guard keyStore.writeToDisk(compact: true) else {
            throw AssetCatalogError.unableToWriteCatalog(destinationURL)
        }
    }

    /// KEYFORMAT attribute ids of the catalog (`keyFormatData` / `keyFormat`).
    private static func keyFormatAttributes(of storage: CUIMutableCommonAssetStorage) -> [UInt32] {
        if storage.responds(to: NSSelectorFromString("keyFormatData")),
           let data = Self.ocCall(storage, "keyFormatData") as? Data,
           let attrs = parseKeyFormat(bytes: [UInt8](data)) {
            return attrs
        }
        if storage.responds(to: NSSelectorFromString("keyFormat")) {
            let fmt = storage.keyFormat()
            let count = Int(fmt.pointee.attributeCount)
            if count > 0, count <= 64 {
                let base = UnsafeRawPointer(fmt).advanced(by: 12).assumingMemoryBound(to: UInt32.self)
                return (0..<count).map { base[$0] }
            }
        }
        return []
    }

    /// KEYFORMAT block: magic, u32, attribute count (u32), then u32 attribute ids.
    private static func parseKeyFormat(bytes: [UInt8]) -> [UInt32]? {
        guard bytes.count >= 16 else { return nil }
        let count = Int(UInt32(bytes[8]) | UInt32(bytes[9]) << 8 | UInt32(bytes[10]) << 16 | UInt32(bytes[11]) << 24)
        guard count > 0, count <= 64, bytes.count >= 12 + count * 4 else { return nil }
        return (0..<count).map { index in
            let offset = 12 + index * 4
            return UInt32(bytes[offset]) | UInt32(bytes[offset + 1]) << 8
                | UInt32(bytes[offset + 2]) << 16 | UInt32(bytes[offset + 3]) << 24
        }
    }

    /// Rewrites only the appearance slot of a packed rendition key.
    private static func patchingAppearance(
        in packed: Data,
        to id: UInt16,
        attributes: [UInt32],
        current: UInt16
    ) -> Data? {
        let bytes = [UInt8](packed)
        // appearance is attribute 7 in current CoreUI (6 in older formats)
        for wanted: UInt32 in [7, 6] {
            guard let slot = attributes.firstIndex(of: wanted), slot * 2 + 1 < bytes.count else { continue }
            let value = UInt16(bytes[slot * 2]) | (UInt16(bytes[slot * 2 + 1]) << 8)
            guard value == current else { continue }
            var out = bytes
            out[slot * 2] = UInt8(id & 0xff)
            out[slot * 2 + 1] = UInt8(id >> 8)
            return Data(out)
        }
        return nil
    }

    /// Calls a zero-argument getter on a private CoreUI object, or returns nil when the
    /// runtime does not implement it (some selectors only exist on newer systems).
    private static func ocCall(_ object: NSObject, _ selectorName: String) -> Any? {
        let selector = NSSelectorFromString(selectorName)
        guard object.responds(to: selector) else { return nil }
        return object.perform(selector)?.takeUnretainedValue()
    }

    private static func appearanceMap(_ raw: Any?) -> [String: UInt16] {
        guard let dictionary = raw as? [AnyHashable: Any] else { return [:] }
        var out: [String: UInt16] = [:]
        for (key, value) in dictionary {
            guard let name = key as? String else { continue }
            if let number = value as? NSNumber {
                out[name] = number.uint16Value
            } else if let number = value as? Int {
                out[name] = UInt16(truncatingIfNeeded: number)
            }
        }
        return out
    }
}

// MARK: - CUICatalog helpers

public extension Rendition {
    /// The rendition key token list this rendition is stored under.
    func renditionKeyList() -> UnsafePointer<renditionkeytoken>? {
        namedLookup.key.keyList()
    }
}

public extension CUICatalog {
    /// Every named lookup in the catalog, grouped by rendition type and sorted.
    func renditionSections(fileURL: URL) -> [CatalogSection] {
        var grouped: [RenditionType: [Rendition]] = [:]
        enumerateNamedLookups { lookup in
            let rendition = Rendition(lookup, catalogFileURL: fileURL)
            grouped[rendition.type, default: []].append(rendition)
        }
        return grouped
            .map { CatalogSection(type: $0.key, items: $0.value.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }) }
            .sorted { lhs, rhs in
                let order = RenditionType.allCases
                let l = order.firstIndex(of: lhs.type) ?? 99
                let r = order.firstIndex(of: rhs.type) ?? 99
                if l == r { return lhs.items.count > rhs.items.count }
                return l < r
            }
    }

    internal var themeStore: CUIStructuredThemeStore { _themeStore() }
}

// MARK: - CSIGenerator convenience

private extension CSIGenerator {
    func prepareToEdit(forRendition rendition: CUIThemeRendition) {
        name = rendition.name()
        blendMode = rendition.blendMode
        colorSpaceID = Int16(truncatingIfNeeded: rendition.colorSpaceID())
        exifOrientation = Int32(rendition.exifOrientation)
        opacity = rendition.opacity
        scaleFactor = UInt32(rendition.scale())
        templateRenderingMode = rendition.templateRenderingMode()
        utiType = rendition.utiType()
        isVectorBased = rendition.isVectorBased()
        excludedFromContrastFilter = false
    }
}
