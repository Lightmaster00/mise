import AppKit
import CoreGraphics
import CoreText
import Foundation

/// A line of text on the canvas: a headline above a phone, a caption under a screenshot.
struct Caption: Codable, Equatable, Identifiable {
    enum Weight: String, Codable, CaseIterable, Identifiable {
        case regular, semibold, bold, heavy
        var id: String { rawValue }
    }
    enum Style: String, Codable, CaseIterable, Identifiable {
        case sans, rounded, serif
        var id: String { rawValue }
    }
    enum Align: String, Codable, CaseIterable, Identifiable {
        case left, center, right
        var id: String { rawValue }
    }

    static let maxLength = 200
    static let maxCount = 12

    var id = UUID()
    var text: String
    /// Center of the text, as a fraction of the canvas (origin top left).
    var x: Double = 0.5
    var y: Double = 0.12
    /// Height of a line, as a fraction of the canvas height.
    var size: Double = 0.06
    var color: RGBA = .black
    var weight: Weight = .bold
    var style: Style = .sans
    var align: Align = .center
    /// Widest a line can be before it wraps, as a fraction of the canvas width.
    var width: Double = 0.85

    init(text: String, y: Double = 0.12) {
        self.text = text
        self.y = y
    }

    mutating func sanitize() {
        func clamp(_ v: Double, _ lo: Double, _ hi: Double, _ fallback: Double) -> Double {
            v.isFinite ? min(max(v, lo), hi) : fallback
        }
        text = String(text.prefix(Self.maxLength))
        x = clamp(x, 0, 1, 0.5)
        y = clamp(y, 0, 1, 0.12)
        size = clamp(size, 0.015, 0.3, 0.06)
        width = clamp(width, 0.1, 1, 0.85)
    }
}

enum CaptionRenderer {
    static func font(_ caption: Caption, pixelSize: CGFloat) -> CTFont {
        let weight: NSFont.Weight
        switch caption.weight {
        case .regular: weight = .regular
        case .semibold: weight = .semibold
        case .bold: weight = .bold
        case .heavy: weight = .heavy
        }
        var font = NSFont.systemFont(ofSize: pixelSize, weight: weight)
        let design: NSFontDescriptor.SystemDesign? = caption.style == .rounded ? .rounded : caption.style == .serif ? .serif : nil
        if let design, let descriptor = font.fontDescriptor.withDesign(design), let styled = NSFont(descriptor: descriptor, size: pixelSize) {
            font = styled
        }
        return font as CTFont
    }

    /// Lays the caption out: its frame on the canvas (CG coordinates, origin bottom left) and the text frame to draw.
    static func layout(_ caption: Caption, canvas: CGRect) -> (rect: CGRect, frame: CTFrame)? {
        let text = caption.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        let pixelSize = max(4, caption.size * canvas.height)
        let alignment: CTTextAlignment = caption.align == .left ? .left : caption.align == .right ? .right : .center
        var align = alignment
        let paragraph = withUnsafeBytes(of: &align) { raw in
            var setting = CTParagraphStyleSetting(spec: .alignment, valueSize: MemoryLayout<CTTextAlignment>.size, value: raw.baseAddress!)
            return CTParagraphStyleCreate(&setting, 1)
        }
        let attributed = NSAttributedString(string: text, attributes: [
            NSAttributedString.Key(kCTFontAttributeName as String): font(caption, pixelSize: pixelSize),
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): caption.color.cgColor,
            NSAttributedString.Key(kCTParagraphStyleAttributeName as String): paragraph,
        ])
        let setter = CTFramesetterCreateWithAttributedString(attributed)
        let maxWidth = caption.width * canvas.width
        let fit = CTFramesetterSuggestFrameSizeWithConstraints(setter, CFRange(location: 0, length: 0), nil,
                                                               CGSize(width: maxWidth, height: .greatestFiniteMagnitude), nil)
        let size = CGSize(width: ceil(min(maxWidth, fit.width)), height: ceil(fit.height))
        let center = CGPoint(x: canvas.minX + caption.x * canvas.width, y: canvas.maxY - caption.y * canvas.height)
        let rect = CGRect(x: center.x - size.width / 2, y: center.y - size.height / 2, width: size.width, height: size.height)
        let frame = CTFramesetterCreateFrame(setter, CFRange(location: 0, length: 0), CGPath(rect: rect, transform: nil), nil)
        return (rect, frame)
    }

    static func draw(_ captions: [Caption], canvas: CGRect, ctx: CGContext) {
        for caption in captions {
            guard let laid = layout(caption, canvas: canvas) else { continue }
            ctx.saveGState()
            ctx.textMatrix = .identity
            CTFrameDraw(laid.frame, ctx)
            ctx.restoreGState()
        }
    }
}

extension Caption.Style {
    var title: String {
        switch self {
        case .sans: return S.fontSans
        case .rounded: return S.fontRounded
        case .serif: return S.fontSerif
        }
    }
}

extension Caption.Weight {
    var title: String {
        switch self {
        case .regular: return S.weightRegular
        case .semibold: return S.weightSemibold
        case .bold: return S.weightBold
        case .heavy: return S.weightHeavy
        }
    }
}

extension Caption.Align {
    var symbol: String {
        switch self {
        case .left: return "text.alignleft"
        case .center: return "text.aligncenter"
        case .right: return "text.alignright"
        }
    }
}
