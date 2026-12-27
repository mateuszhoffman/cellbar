import AppKit
import SwiftUI

enum IconStyle: String, CaseIterable, Identifiable {
    case cells, solid, classic, capsule, ring, line
    var id: Self { self }
    var label: String { rawValue.capitalized }
}

/// The menu bar icon in six styles. They share the same rules: colour only for charging and low, and nothing outlined.
struct BatteryIcon: Equatable {
    enum Plug { case none, charging, idle }
    var percent: Int
    var plug: Plug
    var showsNumber: Bool
    var isLow: Bool
    var style = IconStyle.cells
    /// Off keeps charging black and white. Low is always red.
    var usesColour = true
    /// Replaces the percentage in the Line style.
    var label: String?

    init(power: PowerSnapshot, state: PowerState, showsNumber: Bool) {
        percent = power.percent
        self.showsNumber = showsNumber
        isLow = !power.pluggedIn && power.percent <= 20
        switch state {
        case .battery: plug = .none
        case .charging: plug = .charging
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
            // Digits cut out of the body are light on a light menu bar, so the green has to be deeper there.
            appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? .systemGreen : NSColor(srgbRed: 0.12, green: 0.54, blue: 0.23, alpha: 1)
        }
    }

    func image() -> NSImage {
        let art = switch style {
        case .solid: solid
        case .classic: classic
        case .capsule: capsule
        case .ring: ring
        case .line: line
        case .cells: cells
        }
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
    private var number: String { "\(percent)" }

    // MARK: Styles

    /// After iOS 27: one soft body, the number cut out, the bolt in place of the tip.
    private var solid: Art {
        let body = CGRect(x: 0, y: 1.5, width: showsNumber && percent >= 100 ? 30 : 26, height: 13)
        return Art(width: body.maxX + (plug == .none ? 3 : 9)) { pen in
            pen.body(body, radius: 4.6, level: level, empty: 0.68)
            if showsNumber { pen.cut(Words(number, size: 11.5, weight: .bold), centredIn: body) }
            if plug == .none { pen.tip(after: body, opacity: percent >= 100 ? 1 : 0.68) }
            else { pen.bolt(at: CGPoint(x: body.maxX + 5.1, y: 8), opacity: plug == .charging ? 1 : 0.55) }
        }
    }

    /// Apple's own Mac icon, with the percentage beside it in the menu bar's type.
    private var classic: Art {
        let words = Words(showsNumber ? "\(percent)%" : "", size: 13, weight: .medium)
        let body = CGRect(x: words.width > 0 ? words.width + 5 : 0, y: 2, width: 23, height: 12)
        return Art(width: body.maxX + 3) { pen in
            pen.write(words, x: 0)
            pen.body(body, radius: 4, level: level, empty: 0.46)
            pen.tip(after: body, opacity: percent >= 100 ? 1 : 0.46)
            if plug != .none { pen.bolt(at: CGPoint(x: body.midX, y: 8), scale: 1.22, opacity: plug == .charging ? 1 : 0.7, gap: 1.1) }
        }
    }

    /// After One UI 8.5: a full pill without a tip. The bolt is cut out like the digits.
    private var capsule: Art {
        let plugged = plug != .none
        let body = CGRect(x: 0, y: 1, width: (showsNumber ? (percent >= 100 ? 33 : 29) : 27) + (plugged && showsNumber ? 6 : 0), height: 14)
        return Art(width: body.width) { pen in
            pen.body(body, radius: 7, level: level, empty: 0.68)
            if showsNumber { pen.cut(Words(number, size: 11.5, weight: .bold), centredIn: body.offsetBy(dx: plugged ? 3.6 : 0, dy: 0)) }
            if plugged { pen.cutBolt(at: CGPoint(x: showsNumber ? 8.6 : body.midX, y: 8), scale: 0.84, opacity: plug == .charging ? 1 : 0.4) }
        }
    }

    /// A gauge like the ones on Apple Watch.
    private var ring: Art {
        let words = Words(showsNumber ? "\(percent)%" : "", size: 13, weight: .medium)
        return Art(width: 15 + (words.width > 0 ? words.width + 5 : 0)) { pen in
            pen.ring(centre: CGPoint(x: 7.5, y: 8), radius: 6.2, width: 2.5, level: level)
            if plug != .none { pen.bolt(at: CGPoint(x: 7.5, y: 8), scale: 0.62, opacity: plug == .charging ? 1 : 0.55) }
            pen.write(words, x: 20)
        }
    }

    /// Just the number, with the level as a line under it.
    private var line: Art {
        let words = Words(label ?? (showsNumber ? "\(percent)%" : ""), size: 11, weight: .semibold)
        let bolt: CGFloat = plug == .none ? 0 : 7, width = max(24, words.width + bolt)
        guard words.width > 0 else {
            let bar = CGRect(x: 0, y: 5.5, width: 24, height: 5)
            return Art(width: bar.width + (bolt > 0 ? 9 : 0)) { pen in
                pen.body(bar, radius: 2.5, level: level, empty: 0.34)
                if bolt > 0 { pen.bolt(at: CGPoint(x: bar.maxX + 5.1, y: 8), scale: 0.85, opacity: plug == .charging ? 1 : 0.55) }
            }
        }
        return Art(width: width) { pen in
            let start = (width - words.width - bolt) / 2
            pen.write(words, x: start, baseline: 6.4)
            if bolt > 0 { pen.bolt(at: CGPoint(x: start + words.width + 4.4, y: 10.3), scale: 0.7, opacity: plug == .charging ? 1 : 0.55) }
            pen.body(CGRect(x: 0, y: 1, width: width, height: 3), radius: 1.5, level: level, empty: 0.34)
        }
    }

    /// Five cells that empty one after another.
    private var cells: Art {
        let words = Words(showsNumber ? "\(percent)%" : "", size: 13, weight: .medium)
        let end: CGFloat = 5 * 3.6 + 4 * 1.7, bolt: CGFloat = plug == .none ? 0 : 9
        return Art(width: end + bolt + (words.width > 0 ? words.width + 5 : 0)) { pen in
            for index in 0..<5 {
                let cell = CGRect(x: CGFloat(index) * 5.3, y: 2, width: 3.6, height: 12)
                // Half cells at most: a thinner sliver reads as dirt, not as charge.
                let part = min(1, max(0, level * 5 - CGFloat(index)))
                pen.cell(cell, level: index == 0 && part < 1 ? max(0.25, part) : (part * 2).rounded() / 2)
            }
            if plug != .none { pen.bolt(at: CGPoint(x: end + 5.1, y: 8), opacity: plug == .charging ? 1 : 0.55) }
            pen.write(words, x: end + bolt + 5)
        }
    }

    // MARK: Drawing

    private struct Words {
        let line: CTLine
        let width: CGFloat
        let capHeight: CGFloat
        let ink: CGRect

        init(_ text: String, size: CGFloat, weight: NSFont.Weight) {
            let font = NSFont.monospacedDigitSystemFont(ofSize: size, weight: weight)
            line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [
                .font: font, .kern: size < 13 ? -0.2 : 0, .init(kCTForegroundColorFromContextAttributeName as String): true,
            ]))
            width = text.isEmpty ? 0 : CTLineGetTypographicBounds(line, nil, nil, nil)
            capHeight = font.capHeight
            ink = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        }
    }

    private struct Pen {
        let context: CGContext
        let ink: NSColor
        let fill: NSColor

        func body(_ rect: CGRect, radius: CGFloat, level: CGFloat, empty: CGFloat) {
            context.saveGState()
            context.addPath(Path(roundedRect: rect, cornerRadius: radius, style: .continuous).cgPath)
            context.clip()
            context.setFillColor(ink.withAlphaComponent(empty).cgColor)
            context.fill(rect)
            let full = CGRect(x: rect.minX, y: rect.minY, width: max(2, rect.width * level), height: rect.height)
            context.clear(full)
            context.setFillColor(fill.cgColor)
            context.fill(full)
            context.restoreGState()
        }

        func cell(_ rect: CGRect, level: CGFloat) {
            context.saveGState()
            context.addPath(CGPath(roundedRect: rect, cornerWidth: 1.5, cornerHeight: 1.5, transform: nil))
            context.clip()
            context.setFillColor(ink.withAlphaComponent(0.3).cgColor)
            context.fill(rect)
            let full = CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height * level)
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

        func ring(centre: CGPoint, radius: CGFloat, width: CGFloat, level: CGFloat) {
            context.setLineWidth(width)
            context.setLineCap(.round)
            context.setStrokeColor(ink.withAlphaComponent(0.3).cgColor)
            context.strokeEllipse(in: CGRect(x: centre.x - radius, y: centre.y - radius, width: radius * 2, height: radius * 2))
            context.setStrokeColor(fill.cgColor)
            context.addArc(center: centre, radius: radius, startAngle: .pi / 2, endAngle: .pi / 2 - .pi * 2 * max(0.02, level), clockwise: true)
            context.strokePath()
        }

        func write(_ words: Words, x: CGFloat, baseline: CGFloat? = nil) {
            guard words.width > 0 else { return }
            context.setFillColor(ink.cgColor)
            context.textPosition = CGPoint(x: x, y: baseline ?? 8 - words.capHeight / 2)
            CTLineDraw(words.line, context)
        }

        /// Centred by the drawn shapes, not the advance widths, so a 1 or a 7 doesn't look off to one side.
        func cut(_ words: Words, centredIn rect: CGRect) {
            context.setBlendMode(.destinationOut)
            context.setFillColor(.black)
            context.textPosition = CGPoint(x: rect.midX - words.ink.midX, y: rect.midY - words.capHeight / 2)
            CTLineDraw(words.line, context)
            context.setBlendMode(.normal)
        }

        /// A gap clears a hairline around the bolt where it lies on top of the body, as Apple does.
        func bolt(at centre: CGPoint, scale: CGFloat = 1, opacity: CGFloat, gap: CGFloat = 0) {
            let path = Self.bolt(at: centre, scale: scale)
            if gap > 0 {
                context.setBlendMode(.destinationOut)
                context.setFillColor(.black)
                context.setStrokeColor(.black)
                context.setLineWidth(gap * 2)
                context.setLineJoin(.round)
                context.addPath(path)
                context.drawPath(using: .fillStroke)
                context.setBlendMode(.normal)
            }
            context.setFillColor(ink.withAlphaComponent(opacity).cgColor)
            context.addPath(path)
            context.fillPath()
        }

        func cutBolt(at centre: CGPoint, scale: CGFloat, opacity: CGFloat) {
            context.setBlendMode(.destinationOut)
            context.setFillColor(CGColor(gray: 0, alpha: opacity))
            context.addPath(Self.bolt(at: centre, scale: scale))
            context.fillPath()
            context.setBlendMode(.normal)
        }

        private static func bolt(at centre: CGPoint, scale: CGFloat) -> CGPath {
            let points: [(CGFloat, CGFloat)] = [(1.2, 5.6), (-3.5, -0.8), (-0.4, -0.8), (-1.2, -5.6), (3.5, 0.8), (0.4, 0.8)]
            let path = CGMutablePath()
            path.addLines(between: points.map { CGPoint(x: centre.x + $0.0 * scale, y: centre.y + $0.1 * scale) })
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
