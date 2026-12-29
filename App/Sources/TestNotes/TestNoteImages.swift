// Kv14: the pictures of „Testnotizen“ – JPEG at most 1600 pixels on the long side (quality 0.7), small pictures for
// lists, the demo's generated screens, and the picture of the screen taken when a note starts (before any sheet of
// the note shows): iPhone/iPad draw the window (without the floating button's window), the Mac draws the front window.
#if os(iOS) || os(macOS)
import Foundation
import CoreGraphics
import ImageIO
#if os(iOS)
import UIKit
#else
import AppKit
#endif

/// Kv14: JPEG in and out (CoreGraphics and ImageIO, the same on both platforms).
enum TestNoteImageIO {
    static let maxPixels = 1600
    static let quality: CGFloat = 0.7

    /// A picture as JPEG, at most `maxPixels` on the long side.
    static func jpeg(_ image: CGImage) -> Data? {
        let longSide: Int = max(image.width, image.height)
        guard longSide > 0 else { return nil }
        let picture: CGImage = longSide > maxPixels ? (scaled(image, to: CGFloat(maxPixels) / CGFloat(longSide)) ?? image) : image
        return encode(picture)
    }

    /// Any picture from Fotos or a file (HEIC, PNG, JPEG …) as JPEG, upright and at most `maxPixels` on the long side.
    static func normalized(_ data: Data) -> Data? {
        guard let image = downsampled(data, maxPixel: maxPixels) else { return nil }
        return encode(image)
    }

    /// A small picture (`maxPixel` on the long side), upright.
    static func thumbnail(_ data: Data, maxPixel: Int) -> CGImage? {
        downsampled(data, maxPixel: maxPixel)
    }

    private static func downsampled(_ data: Data, maxPixel: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    private static func scaled(_ image: CGImage, to factor: CGFloat) -> CGImage? {
        let width = Int((CGFloat(image.width) * factor).rounded())
        let height = Int((CGFloat(image.height) * factor).rounded())
        guard width > 0, height > 0, let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()
    }

    private static func encode(_ image: CGImage) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data as CFMutableData, "public.jpeg" as CFString, 1, nil) else {
            return nil
        }
        let options: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: quality]
        CGImageDestinationAddImage(destination, image, options as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return data as Data
    }

    /// The demo's pictures: a made-up screen (bars and cards in calm colours) – no real content.
    static func placeholder(variant: Int) -> Data? {
        let width = 600
        let height = 1200
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        let palettes: [[(CGFloat, CGFloat, CGFloat)]] = [
            [(0.97, 0.95, 0.90), (0.54, 0.35, 0.0), (0.88, 0.84, 0.76)],
            [(0.93, 0.95, 0.97), (0.07, 0.44, 0.50), (0.80, 0.86, 0.90)],
            [(0.96, 0.93, 0.95), (0.55, 0.27, 0.45), (0.88, 0.80, 0.86)],
        ]
        let palette = palettes[abs(variant) % palettes.count]
        func fill(_ color: (CGFloat, CGFloat, CGFloat), _ rect: CGRect, radius: CGFloat = 18) {
            context.setFillColor(red: color.0, green: color.1, blue: color.2, alpha: 1)
            context.addPath(CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil))
            context.fillPath()
        }
        // CoreGraphics counts from the bottom: the head bar at the top, then cards.
        fill(palette[0], CGRect(x: 0, y: 0, width: width, height: height), radius: 0)
        fill(palette[1], CGRect(x: 40, y: height - 150, width: 300, height: 44), radius: 12)
        for row in 0..<5 {
            let top: CGFloat = CGFloat(height - 260 - row * 170)
            fill(palette[2], CGRect(x: 40, y: top - 130, width: CGFloat(width - 80), height: 130))
            fill(palette[1], CGRect(x: 70, y: top - 55, width: CGFloat(180 + (row * 37 + variant * 53) % 200), height: 22), radius: 8)
        }
        fill(palette[1], CGRect(x: CGFloat(width / 2 - 90), y: 50, width: 180, height: 56), radius: 26)
        guard let image = context.makeImage() else { return nil }
        return encode(image)
    }
}

/// Kv14: the picture of the screen when a note starts.
@MainActor
enum TestNoteCapture {
    #if os(iOS)
    /// The front scene's windows as one picture – every window except `excluded` (the floating button), in their order.
    static func screen(excluding excluded: UIWindow?) -> Data? {
        guard let scene = TestNoteCapture.activeScene else { return nil }
        let windows: [UIWindow] = scene.windows
            .filter { $0 !== excluded && !$0.isHidden && $0.alpha > 0.01 && $0.bounds.width > 0 }
            .sorted { $0.windowLevel.rawValue < $1.windowLevel.rawValue }
        guard let main = windows.first(where: \.isKeyWindow) ?? windows.first else { return nil }
        let bounds: CGRect = main.bounds
        let longSide: CGFloat = max(bounds.width, bounds.height)
        let format = UIGraphicsImageRendererFormat()
        format.scale = min(max(main.traitCollection.displayScale, 1), CGFloat(TestNoteImageIO.maxPixels) / max(longSide, 1))
        format.opaque = true
        let image: UIImage = UIGraphicsImageRenderer(bounds: bounds, format: format).image { _ in
            for window in windows {
                let frame: CGRect = window.frame.offsetBy(dx: -main.frame.minX, dy: -main.frame.minY)
                window.drawHierarchy(in: frame, afterScreenUpdates: false)
            }
        }
        return image.jpegData(compressionQuality: TestNoteImageIO.quality)
    }

    /// The scene in front (active, else the first one in the foreground).
    static var activeScene: UIWindowScene? {
        let scenes: [UIWindowScene] = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.first { $0.activationState == .foregroundActive }
            ?? scenes.first { $0.activationState == .foregroundInactive }
    }
    #else
    /// The front window (and the window it shows a sheet of), never one of `excluded` (the notes' own windows).
    static func frontWindows(excluding excluded: [NSWindow]) -> [Data] {
        var windows: [NSWindow] = []
        func add(_ window: NSWindow?) {
            guard let window, window.isVisible, !excluded.contains(where: { $0 === window }),
                  !windows.contains(where: { $0 === window }) else { return }
            windows.append(window)
        }
        if let key = NSApp.keyWindow, !excluded.contains(where: { $0 === key }) {
            let parent: NSWindow = key.sheetParent ?? key
            let sheet: NSWindow? = key.sheetParent == nil ? key.attachedSheet : key
            add(parent)
            add(sheet)
        } else if let main = NSApp.mainWindow, !excluded.contains(where: { $0 === main }) {
            add(main)
            add(main.attachedSheet)
        } else if let main = MainWindow.existing {
            add(main)
            add(main.attachedSheet)
        }
        return windows.prefix(2).compactMap { picture(of: $0) }
    }

    /// One window as it is drawn, title bar included (`cacheDisplay`).
    static func picture(of window: NSWindow) -> Data? {
        guard let view: NSView = window.contentView?.superview ?? window.contentView, view.bounds.width > 0,
              let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return nil }
        view.cacheDisplay(in: view.bounds, to: rep)
        guard let image = rep.cgImage else { return nil }
        return TestNoteImageIO.jpeg(image)
    }
    #endif
}
#endif
