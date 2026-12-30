import CoreImage
import UIKit
import Vision

/// Local dark-icon generation: cut the subject out of the light icon and
/// composite it on a deep-gray gradient (#282828 → #101010), Apple-style.
/// Subject extraction uses Vision's foreground-instance mask (the same
/// on-device model as Photos' lift-subject); when Vision finds nothing,
/// a corner-color flood fill from the edges is the fallback. The logo's
/// shape and colors are never altered — only the background changes.
enum DarkIconComposer {
    static func compose(from light: UIImage) -> UIImage? {
        guard let subject = visionSubject(from: light) ?? floodSubject(from: light) else {
            return nil
        }
        let size = CGSize(width: 1024, height: 1024)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { context in
            let cg = context.cgContext
            let colors = [
                UIColor(red: 0x28 / 255, green: 0x28 / 255, blue: 0x28 / 255, alpha: 1).cgColor,
                UIColor(red: 0x10 / 255, green: 0x10 / 255, blue: 0x10 / 255, alpha: 1).cgColor,
            ] as CFArray
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                         colors: colors, locations: [0, 1]) {
                cg.drawLinearGradient(gradient,
                                      start: CGPoint(x: 512, y: 0),
                                      end: CGPoint(x: 512, y: 1024),
                                      options: [])
            }
            // Subject centered with ~18% margin, aspect preserved.
            let inset: CGFloat = 1024 * 0.18
            let box = CGRect(x: inset, y: inset, width: 1024 - inset * 2, height: 1024 - inset * 2)
            let scale = min(box.width / subject.size.width, box.height / subject.size.height)
            let drawn = CGSize(width: subject.size.width * scale,
                               height: subject.size.height * scale)
            subject.draw(in: CGRect(x: (1024 - drawn.width) / 2,
                                    y: (1024 - drawn.height) / 2,
                                    width: drawn.width, height: drawn.height))
        }
    }

    // MARK: Vision subject lift

    private static func visionSubject(from image: UIImage) -> UIImage? {
        // VNGenerateForegroundInstanceMaskRequest is iOS 17+; the app
        // targets iOS 16, so gate it and fall back to the flood fill.
        guard #available(iOS 17.0, *) else { return nil }
        guard let cg = image.cgImage else { return nil }
        let request = VNGenerateForegroundInstanceMaskRequest()
        let handler = VNImageRequestHandler(cgImage: cg, options: [:])
        do {
            try handler.perform([request])
        } catch {
            return nil
        }
        guard let result = request.results?.first, !result.allInstances.isEmpty else {
            return nil
        }
        do {
            let buffer = try result.generateMaskedImage(
                ofInstances: result.allInstances, from: handler, croppedToInstancesExtent: true)
            let ci = CIImage(cvPixelBuffer: buffer)
            let context = CIContext(options: nil)
            guard let out = context.createCGImage(ci, from: ci.extent) else { return nil }
            return UIImage(cgImage: out)
        } catch {
            return nil
        }
    }

    // MARK: Corner-color flood fill fallback

    private static func floodSubject(from image: UIImage) -> UIImage? {
        let side = 512
        guard let cg = image.cgImage else { return nil }
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        guard let context = CGContext(
            data: &pixels, width: side, height: side,
            bitsPerComponent: 8, bytesPerRow: side * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.draw(cg, in: CGRect(x: 0, y: 0, width: side, height: side))

        func offset(_ x: Int, _ y: Int) -> Int { (y * side + x) * 4 }
        // Background = average of the four corners.
        var bg = [0, 0, 0]
        for (x, y) in [(2, 2), (side - 3, 2), (2, side - 3), (side - 3, side - 3)] {
            let o = offset(x, y)
            bg[0] += Int(pixels[o]); bg[1] += Int(pixels[o + 1]); bg[2] += Int(pixels[o + 2])
        }
        bg = bg.map { $0 / 4 }
        func isBackground(_ x: Int, _ y: Int) -> Bool {
            let o = offset(x, y)
            let dr = Int(pixels[o]) - bg[0]
            let dg = Int(pixels[o + 1]) - bg[1]
            let db = Int(pixels[o + 2]) - bg[2]
            return dr * dr + dg * dg + db * db < 48 * 48
        }

        var visited = [Bool](repeating: false, count: side * side)
        var queue: [(Int, Int)] = []
        for x in 0..<side { queue.append((x, 0)); queue.append((x, side - 1)) }
        for y in 0..<side { queue.append((0, y)); queue.append((side - 1, y)) }
        var head = 0
        while head < queue.count {
            let (x, y) = queue[head]; head += 1
            guard x >= 0, y >= 0, x < side, y < side, !visited[y * side + x] else { continue }
            visited[y * side + x] = true
            guard isBackground(x, y) else { continue }
            pixels[offset(x, y) + 3] = 0
            queue.append((x + 1, y)); queue.append((x - 1, y))
            queue.append((x, y + 1)); queue.append((x, y - 1))
        }

        guard let provider = CGDataProvider(data: Data(pixels) as CFData),
              let out = CGImage(width: side, height: side,
                                bitsPerComponent: 8, bitsPerPixel: 32,
                                bytesPerRow: side * 4,
                                space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                                provider: provider, decode: nil,
                                shouldInterpolate: true, intent: .defaultIntent) else { return nil }
        return UIImage(cgImage: out)
    }
}
