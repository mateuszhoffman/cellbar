// Cuts the app icon sizes from the artwork: swift tools/make-icon.swift
// The artwork was made with GPT Image, then cropped, masked to the macOS icon shape and lifted slightly here.
import AppKit
import SwiftUI

let out = "Sources/Assets.xcassets/AppIcon.appiconset"
let art = CIImage(contentsOf: URL(fileURLWithPath: "tools/icon-artwork.png"))!
let lifted = art.applyingFilter("CIGammaAdjust", parameters: ["inputPower": 0.86])
let side = art.extent.width, crop = side * 0.80
let picture = CIContext().createCGImage(lifted, from: CGRect(x: (side - crop) / 2, y: (side - crop) / 2 + side * 0.004, width: crop, height: crop))!

func draw(_ pixels: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    let context = NSGraphicsContext(bitmapImageRep: rep)!.cgContext
    context.scaleBy(x: CGFloat(pixels) / 1024, y: CGFloat(pixels) / 1024)
    context.interpolationQuality = .high
    let frame = CGRect(x: 100, y: 100, width: 824, height: 824)
    let shape = Path(roundedRect: frame, cornerRadius: 185, style: .continuous).cgPath
    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: -10 * CGFloat(pixels) / 1024), blur: 24 * CGFloat(pixels) / 1024, color: CGColor(gray: 0, alpha: 0.35))
    context.addPath(shape)
    context.setFillColor(gray: 0.12, alpha: 1)
    context.fillPath()
    context.restoreGState()
    context.addPath(shape)
    context.clip()
    context.draw(picture, in: frame)
    // A fine lighter edge keeps the dark shape visible on a dark Dock.
    context.addPath(shape)
    context.setStrokeColor(gray: 1, alpha: 0.14)
    context.setLineWidth(6)
    context.strokePath()
    return rep.representation(using: .png, properties: [:])!
}

var images: [[String: String]] = []
for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = "icon-\(size)@\(scale)x.png"
        try draw(size * scale).write(to: URL(fileURLWithPath: "\(out)/\(name)"))
        images.append(["idiom": "mac", "size": "\(size)x\(size)", "scale": "\(scale)x", "filename": name])
    }
}
let info: [String: Any] = ["images": images, "info": ["author": "xcode", "version": 1]]
try JSONSerialization.data(withJSONObject: info, options: [.prettyPrinted, .sortedKeys]).write(to: URL(fileURLWithPath: "\(out)/Contents.json"))
