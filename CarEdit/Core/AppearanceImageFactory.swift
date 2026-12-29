import CoreGraphics
import CoreImage
import UIKit

/// Quick "candidate" images for the iOS 18 dark / tinted icon slots, so a variant can be
/// added without leaving the app: start from the icon's current artwork and let these
/// filters darken (深色) or desaturate (着色) it. The result is written as real pixels —
/// nothing at runtime tints it — so it can be replaced later with hand-made artwork
/// through 「选择图片」.
enum AppearanceImageFactory {

    private static let context = CIContext(options: nil)

    /// 深色：整体压暗（亮度 -0.30、对比 +6%），再叠一层约 22% 的黑，
    /// 让浅色背景真正变暗而不是发灰。
    static func autoDark(from image: CGImage) -> CGImage? {
        apply(image) { input in
            let controls = CIFilter(name: "CIColorControls")
            controls?.setValue(input, forKey: kCIInputImageKey)
            controls?.setValue(-0.30, forKey: kCIInputBrightnessKey)
            controls?.setValue(0.94, forKey: kCIInputSaturationKey)
            controls?.setValue(1.06, forKey: kCIInputContrastKey)
            guard let darkened = controls?.outputImage else { return nil }
            let veil = CIImage(color: CIColor(red: 0, green: 0, blue: 0, alpha: 0.22))
                .cropped(to: darkened.extent)
            return veil.composited(over: darkened)
        }
    }

    /// 着色：转成灰度蒙版（饱和度 0、对比 +12%、亮度 +4%），系统会按亮度上色。
    static func autoTinted(from image: CGImage) -> CGImage? {
        apply(image) { input in
            let controls = CIFilter(name: "CIColorControls")
            controls?.setValue(input, forKey: kCIInputImageKey)
            controls?.setValue(0.04, forKey: kCIInputBrightnessKey)
            controls?.setValue(0.0, forKey: kCIInputSaturationKey)
            controls?.setValue(1.12, forKey: kCIInputContrastKey)
            return controls?.outputImage
        }
    }

    private static func apply(_ image: CGImage, _ transform: (CIImage) -> CIImage?) -> CGImage? {
        let input = CIImage(cgImage: image)
        guard let output = transform(input) else { return nil }
        return context.createCGImage(output, from: input.extent)
    }
}
