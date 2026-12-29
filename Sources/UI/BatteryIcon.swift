import AppKit
import SwiftUI

/// Every style is a set of cells; only their shape and order differ.
enum IconStyle: String, CaseIterable, Identifiable {
    case bars, pack, slant, dots, grid, stack
    var id: Self { self }
    var label: String {
        switch self {
        case .bars: String(localized: "Bars")
        case .pack: String(localized: "Pack")
        case .slant: String(localized: "Slant")
        case .dots: String(localized: "Dots")
        case .grid: String(localized: "Grid")
        case .stack: String(localized: "Stack")
        }
    }
}

/// The menu bar icon in six styles. They share the same rules: colour only for charging and low, and nothing outlined.
struct BatteryIcon: Equatable {
    enum Plug { case none, charging, idle }
    var percent: Int
    var plug: Plug
    var showsNumber: Bool
    var isLow: Bool
    var style = IconStyle.bars
    /// Off keeps charging black and white. Low is always red.
    var usesColour = true

    init(power: PowerSnapshot, state: PowerState, showsNumber: Bool) {
        percent = power.percent
        self.showsNumber = showsNumber
        isLow = !power.pluggedIn && power.percent <= 20
        switch state {
        case .battery: plug = .none
        case .charging, .calibrating, .pastLimit: plug = .charging
        case .full, .holding, .waiting: plug = .idle // plugged in, nothing flowing
        }
    }

    static func preview(_ style: IconStyle, store: Store) -> BatteryIcon {
        var icon = BatteryIcon(power: store.power, state: store.state, showsNumber: true)
        icon.style = style
        icon.usesColour = store.usesColour
        return icon
    }

    /// Green while charging, red when low. Otherwise a template, which macOS colours for any menu bar.
    private var colour: NSColor? {
        if isLow { return .systemRed }
        guard plug == .charging, usesColour else { return nil }
        return NSColor(name: nil) { appearance in
            // System green is too pale on a light menu bar.
            appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? .systemGreen : NSColor(srgbRed: 0.12, green: 0.54, blue: 0.23, alpha: 1)
        }
    }

    func image() -> NSImage {
        let art = art
        let image = NSImage(size: NSSize(width: ceil(art.width), height: 16), flipped: false) { _ in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            let ink = colour == nil ? NSColor.black : NSColor.labelColor.withAlphaComponent(1)
            art.draw(Pen(context: context, ink: ink, fill: colour ?? ink))
            return true
        }
        image.isTemplate = colour == nil
        return image
    }

    private struct Art { var width: CGFloat; var draw: (Pen) -> Void }
    private var level: CGFloat { CGFloat(percent) / 100 }

    // MARK: Styles

    /// The cells from first to last, each at y 1 to 15. Sideways cells fill from the left, the others from the bottom.
    private var shape: (cells: [CGPath], width: CGFloat, sideways: Bool) {
        func round(_ rect: CGRect, _ radius: CGFloat) -> CGPath { CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil) }
        let five = (0..<5).map(CGFloat.init)
        switch style {
        case .bars:
            return (five.map { round(CGRect(x: $0 * 5.3, y: 2, width: 3.6, height: 12), 1.5) }, 24.8, false)
        case .pack: // a battery, cut into cells
            return (five.map {
                let left: CGFloat = $0 == 0 ? 3.6 : 0.7, right: CGFloat = $0 == 4 ? 3.6 : 0.7
                return UnevenRoundedRectangle(topLeadingRadius: left, bottomLeadingRadius: left, bottomTrailingRadius: right, topTrailingRadius: right, style: .continuous)
                    .path(in: CGRect(x: $0 * 5.5, y: 2, width: 4.5, height: 12)).cgPath
            }, 26.5, true)
        case .slant:
            return (five.map {
                let x = $0 * 5.5, path = CGMutablePath()
                let corners = [CGPoint(x: x, y: 2), CGPoint(x: x + 3.8, y: 2), CGPoint(x: x + 6.8, y: 14), CGPoint(x: x + 3, y: 14)]
                path.move(to: CGPoint(x: x + 1.9, y: 2))
                for index in 1...4 { path.addArc(tangent1End: corners[index % 4], tangent2End: corners[(index + 1) % 4], radius: 1) }
                path.closeSubpath()
                return path
            }, 28.8, false)
        case .dots:
            return (five.map { CGPath(ellipseIn: CGRect(x: $0 * 6.4, y: 5.5, width: 5, height: 5), transform: nil) }, 30.6, true)
        case .grid: // ten cells, a tenth each
            return (five.flatMap { column in [2, 8.5].map { round(CGRect(x: column * 5.5, y: $0, width: 4.5, height: 5.5), 1.2) } }, 26.5, false)
        case .stack:
            return (five.map { round(CGRect(x: 0, y: 1 + $0 * 3, width: 16, height: 2), 0.9) }, 16, true)
        }
    }

    private var art: Art {
        let words = Words(showsNumber ? Wording.percent(percent) : ""), shape = shape
        let end = shape.width + (style == .pack ? 3 : 0), bolt: CGFloat = plug == .none ? 0 : 9
        return Art(width: end + bolt + (words.width > 0 ? words.width + 5 : 0)) { pen in
            for (index, cell) in shape.cells.enumerated() {
                let part = min(1, max(0, level * CGFloat(shape.cells.count) - CGFloat(index)))
                // Half cells at most: a thinner sliver reads as dirt, not as charge.
                let half = shape.cells.count > 5 ? part.rounded() : (part * 2).rounded() / 2
                pen.cell(cell, level: index == 0 ? max(shape.cells.count > 5 ? 1 : 0.35, half) : half, sideways: shape.sideways)
            }
            if style == .pack { pen.tip(after: CGRect(x: 0, y: 2, width: shape.width, height: 12), opacity: percent >= 100 ? 1 : 0.3) }
            if plug != .none { pen.bolt(at: CGPoint(x: end + 5.1, y: 8), opacity: plug == .charging ? 1 : 0.55) }
            pen.write(words, x: end + bolt + 5)
        }
    }

    // MARK: Drawing

    private struct Words {
        let line: CTLine
        let width: CGFloat
        let capHeight: CGFloat

        init(_ text: String) {
            let font = NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .medium)
            line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [
                .font: font, .init(kCTForegroundColorFromContextAttributeName as String): true,
            ]))
            width = text.isEmpty ? 0 : CTLineGetTypographicBounds(line, nil, nil, nil)
            capHeight = font.capHeight
        }
    }

    private struct Pen {
        let context: CGContext
        let ink: NSColor
        let fill: NSColor

        func cell(_ path: CGPath, level: CGFloat, sideways: Bool) {
            let rect = path.boundingBoxOfPath
            context.saveGState()
            context.addPath(path)
            context.clip()
            context.setFillColor(ink.withAlphaComponent(0.3).cgColor)
            context.fill(rect)
            let full = CGRect(x: rect.minX, y: rect.minY, width: rect.width * (sideways ? level : 1), height: rect.height * (sideways ? 1 : level))
            context.clear(full)
            context.setFillColor(fill.cgColor)
            context.fill(full)
            context.restoreGState()
        }

        /// A half dome, set off by a hairline gap.
        func tip(after rect: CGRect, opacity: CGFloat) {
            context.saveGState()
            context.clip(to: CGRect(x: rect.maxX + 1, y: rect.minY, width: 2, height: rect.height))
            context.setFillColor(ink.withAlphaComponent(opacity).cgColor)
            context.fillEllipse(in: CGRect(x: rect.maxX - 1.2, y: rect.midY - 2.2, width: 4, height: 4.4))
            context.restoreGState()
        }

        func write(_ words: Words, x: CGFloat) {
            guard words.width > 0 else { return }
            context.setFillColor(ink.cgColor)
            context.textPosition = CGPoint(x: x, y: 8 - words.capHeight / 2)
            CTLineDraw(words.line, context)
        }

        func bolt(at centre: CGPoint, opacity: CGFloat) {
            context.setFillColor(ink.withAlphaComponent(opacity).cgColor)
            context.addPath(Self.bolt(at: centre))
            context.fillPath()
        }

        private static func bolt(at centre: CGPoint) -> CGPath {
            let points: [(CGFloat, CGFloat)] = [(1.2, 5.6), (-3.5, -0.8), (-0.4, -0.8), (-1.2, -5.6), (3.5, 0.8), (0.4, 0.8)]
            let path = CGMutablePath()
            path.addLines(between: points.map { CGPoint(x: centre.x + $0.0, y: centre.y + $0.1) })
            path.closeSubpath()
            return path
        }
    }
}

extension BatteryIcon {
    /// Every style in every state, enlarged, on a dark and a light bar. For checking the drawing: --icons FILE.
    static func writeSheet(to file: String) {
        let states = [(100, false, false), (89, false, false), (64, false, false), (35, false, false), (18, false, false), (7, false, false), (30, true, true), (72, true, true), (80, true, false)]
        let scale: CGFloat = 3, step = 84, width = states.count * step + 10, row = 24, styles = IconStyle.allCases
        let half = styles.count * row + 8
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width * 3, pixelsHigh: half * 2 * 3, bitsPerSample: 8, samplesPerPixel: 4,
                                   hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSGraphicsContext.current?.cgContext.scaleBy(x: scale, y: scale)
        for dark in [true, false] {
            let bottom = dark ? half : 0
            NSAppearance(named: dark ? .darkAqua : .aqua)!.performAsCurrentDrawingAppearance {
                (dark ? NSColor.black : NSColor(white: 0.93, alpha: 1)).setFill()
                NSRect(x: 0, y: bottom, width: width, height: half).fill()
                for (line, style) in styles.enumerated() {
                    for (column, state) in states.enumerated() {
                        let power = PowerSnapshot(percent: state.0, pluggedIn: state.1, charging: state.2)
                        let limit = ChargeLimit(percent: 80, options: [80], on: true, paused: false)
                        var icon = BatteryIcon(power: power, state: PowerState(power, limit: limit), showsNumber: true)
                        icon.style = style
                        let image = icon.image()
                        let shown = NSImage(size: image.size, flipped: false) { rect in
                            image.draw(in: rect)
                            if image.isTemplate { (dark ? NSColor.white : NSColor.black).set(); rect.fill(using: .sourceAtop) }
                            return true
                        }
                        shown.draw(in: NSRect(origin: NSPoint(x: column * step + 8, y: bottom + half - 4 - (line + 1) * row + 4), size: image.size))
                    }
                }
            }
        }
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(filePath: file))
    }
}
