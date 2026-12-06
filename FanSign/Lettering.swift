import CoreText
import NaturalLanguage
import UIKit

struct LetterPaths {
    let glyphs: [CGPath]
    let joined: CGPath
    let bounds: CGRect
    let radius: CGFloat

    init(glyphs: [CGPath], radius: CGFloat) {
        self.glyphs = glyphs
        self.radius = radius
        let combined = CGMutablePath()
        for glyph in glyphs { combined.addPath(glyph) }
        self.joined = combined
        self.bounds = combined.isEmpty ? .zero : combined.boundingBoxOfPath.insetBy(dx: -radius, dy: -radius)
    }
}

enum Lettering {
    static let verticalPresentation: [Character: Character] = [
        "、": "︑", "。": "︒", "，": "︐", "．": "︒", "：": "︓", "；": "︔",
        "！": "︕", "？": "︖", "（": "︵", "）": "︶", "(": "︵", ")": "︶",
        "「": "﹁", "」": "﹂", "『": "﹃", "』": "﹄", "【": "︻", "】": "︼",
        "［": "﹇", "］": "﹈", "〈": "︿", "〉": "﹀", "《": "︽", "》": "︾",
        "ー": "｜", "—": "︱", "…": "︙", "‥": "︰"
    ]

    static func verticalGlyph(_ character: Character) -> (text: String, rotation: Double) {
        if let mapped = Self.verticalPresentation[character] { return (String(mapped), 0) }
        let rotated = character.unicodeScalars.allSatisfy { (0x21...0x7E).contains($0.value) }
        return (String(character), rotated ? -.pi / 2 : 0)
    }

    static func lines(_ text: String, layout: TextLayout) -> [String] {
        let explicit = text.components(separatedBy: .newlines)
        guard explicit.count == 1, layout == .two, text.count > 1 else { return explicit }
        let half = (text.count + 1) / 2
        var middle = text.index(text.startIndex, offsetBy: half)
        if text.count >= 7 {
            let tokenizer = NLTokenizer(unit: .word)
            tokenizer.string = text
            tokenizer.setLanguage(.japanese)
            let candidates = tokenizer.tokens(for: text.startIndex..<text.endIndex).map(\.upperBound)
            let safe = candidates.filter { index in
                let length = text.distance(from: text.startIndex, to: index)
                return length >= half - 2 && length <= half + 2 && index < text.endIndex &&
                    !"、。！？!?」』）】".contains(text[index])
            }
            if let nearest = safe.min(by: {
                abs(text.distance(from: text.startIndex, to: $0) - half) < abs(text.distance(from: text.startIndex, to: $1) - half)
            }) { middle = nearest }
        }
        return [String(text[..<middle]), String(text[middle...])]
    }

    static func paths(for work: Work) -> LetterPaths {
        let style = work.style
        let size = style.heightMM
        guard !work.unfinished, !style.hidden, size > 0 else { return .init(glyphs: [], radius: 0) }
        let font = CTFontCreateWithName(style.font as CFString, size, nil)
        let lines = Self.lines(work.text, layout: style.layout)
        var paths: [CGPath] = []
        var index = 0
        for (row, text) in lines.enumerated() {
            if style.layout == .vertical {
                for (column, character) in text.enumerated() {
                    let vertical = Self.verticalGlyph(character)
                    let shaped = Self.shape(vertical.text, font: font, spacing: 0)
                    let punctuation = "、。，．".contains(character)
                    let pivot = CGPoint(x: -Double(row) * size * 1.14 + (punctuation ? size * 0.25 : 0),
                                        y: -Double(column) * (size + style.spacingMM) + (punctuation ? size * 0.27 : 0))
                    for path in shaped.paths.map(\.path) {
                        let box = path.boundingBoxOfPath
                        var transform = CGAffineTransform(translationX: pivot.x, y: pivot.y)
                            .rotated(by: vertical.rotation)
                            .translatedBy(x: -box.midX, y: -box.midY)
                        if let placed = path.copy(using: &transform) { paths.append(Self.adjust(placed, index: index, style: style)) }
                    }
                    index += 1
                }
                continue
            }
            let shaped = Self.shape(text, font: font, spacing: style.spacingMM)
            for glyph in shaped.paths {
                let relative = shaped.width > 0 ? glyph.x / shaped.width - 0.5 : 0
                let x = glyph.x - shaped.width / 2
                let lineY = -Double(row) * size * 1.10
                let shapedPosition: (Double, Double)
                switch style.layout {
                case .arc: shapedPosition = (-size * 1.8 * relative * relative, -relative * 0.65)
                case .wave: shapedPosition = (sin(relative * .pi * 2) * size * 0.23, cos(relative * .pi * 2) * 0.24)
                case .zigzag: shapedPosition = (glyph.index.isMultiple(of: 2) ? size * 0.16 : -size * 0.16, 0)
                default: shapedPosition = (0, 0)
                }
                var transform = CGAffineTransform(translationX: x, y: lineY + shapedPosition.0)
                    .rotated(by: shapedPosition.1)
                if let placed = glyph.path.copy(using: &transform) {
                    paths.append(Self.adjust(placed, index: index + glyph.index, style: style))
                }
            }
            index += text.count
        }
        guard !paths.isEmpty else { return .init(glyphs: [], radius: 0) }
        var union = CGRect.null
        for path in paths { union = union.union(path.boundingBoxOfPath) }
        var placement = CGAffineTransform(translationX: work.board.width / 2 + style.xMM,
                                           y: work.board.height / 2 + style.yMM)
            .rotated(by: style.rotation * .pi / 180)
            .translatedBy(x: -union.midX, y: -union.midY)
        let positioned = paths.compactMap { $0.copy(using: &placement) }
        let effectSpread: CGFloat = [.puff, .neon, .shadow].contains(style.effect) ? 4 : 0
        return .init(glyphs: positioned, radius: (Outline.radii(style.outlines).last ?? 0) + style.boldMM + effectSpread)
    }

    private struct ShapedGlyph {
        let path: CGPath
        let x: CGFloat
        let index: Int
    }

    private static func shape(_ text: String, font: CTFont, spacing: Double)
        -> (paths: [ShapedGlyph], width: CGFloat) {
        let attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTKernAttributeName as String): spacing,
            NSAttributedString.Key(kCTLanguageAttributeName as String): "ja"
        ]
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attributes))
        let runs = CTLineGetGlyphRuns(line) as! [CTRun]
        var result: [ShapedGlyph] = []
        let utf16Offsets = text.indices.map { $0.utf16Offset(in: text) }
        for run in runs {
            let values = CTRunGetAttributes(run) as NSDictionary
            let runFont = (values[kCTFontAttributeName] as! CTFont)
            let count = CTRunGetGlyphCount(run)
            guard count > 0 else { continue }
            var glyphs = Array(repeating: CGGlyph(), count: count)
            var points = Array(repeating: CGPoint.zero, count: count)
            var indices = Array(repeating: CFIndex(), count: count)
            CTRunGetGlyphs(run, CFRange(location: 0, length: count), &glyphs)
            CTRunGetPositions(run, CFRange(location: 0, length: count), &points)
            CTRunGetStringIndices(run, CFRange(location: 0, length: count), &indices)
            for i in 0..<count {
                guard let path = CTFontCreatePathForGlyph(runFont, glyphs[i], nil), !path.isEmpty else { continue }
                let character = utf16Offsets.lastIndex { $0 <= indices[i] } ?? 0
                result.append(.init(path: path, x: points[i].x, index: character))
            }
        }
        return (result, CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil)))
    }

    private static func adjust(_ path: CGPath, index: Int, style: LetterStyle) -> CGPath {
        guard let adjust = style.glyphs.first(where: { $0.index == index }) else { return path }
        let center = path.boundingBoxOfPath
        var transform = CGAffineTransform(translationX: center.midX + adjust.xMM, y: center.midY + adjust.yMM)
            .rotated(by: adjust.rotation * .pi / 180)
            .scaledBy(x: adjust.scale, y: adjust.scale)
            .translatedBy(x: -center.midX, y: -center.midY)
        return path.copy(using: &transform) ?? path
    }

    static func fallbackCount(_ text: String, font name: String) -> Int {
        let font = CTFontCreateWithName(name as CFString, 20, nil)
        return text.filter { character in
            let source = Array(String(character).utf16)
            guard !character.isWhitespace else { return false }
            var glyphs = Array(repeating: CGGlyph(), count: source.count)
            return !CTFontGetGlyphsForCharacters(font, source, &glyphs, source.count)
        }.count
    }
}

enum SignArtwork {
    typealias Images = [String: CGImage]

    static func boardPath(_ board: Board, inset: CGFloat = 0) -> CGPath {
        let rect = CGRect(origin: .zero, size: board.size).insetBy(dx: inset, dy: inset)
        if board.shape != .fan { return CGPath(rect: rect, transform: nil) }
        return CGPath(roundedRect: rect, cornerWidth: max(0, board.width * 0.42 - inset),
                      cornerHeight: max(0, board.height * 0.41 - inset), transform: nil)
    }

    static func draw(_ work: Work, in c: CGContext, paths: LetterPaths? = nil,
                     images: Images = [:], face: Bool = true) {
        let paths = paths ?? Lettering.paths(for: work)
        c.saveGState()
        if face && work.board.shape != .letters && !work.inkSaver {
            c.setFillColor(Swatch.color(work.board.background))
            c.addPath(Self.boardPath(work.board))
            c.fillPath()
        }
        let map: (UInt32) -> UInt32 = { work.safeColors ? ColorProof.safe($0, store: work.store, paper: work.paper) : $0 }
        if !paths.glyphs.isEmpty {
            let style = work.style
            let groups = style.separate ? paths.glyphs : [paths.glyphs.dropFirst().reduce(paths.glyphs[0]) {
                $0.union($1, using: .winding)
            }]
            let radii = Outline.radii(style.outlines)
            c.setLineJoin(.round)
            c.setLineCap(.round)
            for path in groups {
                if style.effect == .neon {
                    for spread in [7.0, 3.5, 1.8] {
                        c.saveGState()
                        c.setShadow(offset: .zero, blur: spread * min(18, max(1, abs(c.ctm.a))), color: Swatch.color(map(style.fill), alpha: 0.48))
                        Self.silhouette(path, radius: (radii.last ?? 0) + spread / 3, color: map(style.fill), in: c)
                        c.restoreGState()
                    }
                }
                if style.effect == .shadow {
                    c.saveGState()
                    c.translateBy(x: 3, y: -3)
                    Self.silhouette(path, radius: (radii.last ?? 0) + 0.5, color: Swatch.ink, in: c)
                    c.restoreGState()
                }
                for i in style.outlines.indices.reversed() {
                    Self.silhouette(path, radius: radii[i] + style.boldMM, color: map(style.outlines[i].color), in: c)
                }
                Self.fill(path, style: style, primary: map(style.fill), secondary: map(style.second), in: c)
                if style.effect == .rhinestone {
                    Self.rhinestones(around: path, offset: (radii.last ?? 0) + style.boldMM + 1.3, in: c)
                }
            }
        }
        for sticker in work.stickers where !sticker.hidden { Self.sticker(sticker, work: work, images: images, in: c) }
        c.restoreGState()
    }

    private static func silhouette(_ path: CGPath, radius: Double, color: UInt32, in c: CGContext) {
        c.setFillColor(Swatch.color(color))
        c.addPath(path)
        c.fillPath()
        guard radius > 0 else { return }
        c.setStrokeColor(Swatch.color(color))
        c.setLineWidth(radius * 2)
        c.addPath(path)
        c.strokePath()
    }

    private static func fill(_ path: CGPath, style: LetterStyle, primary: UInt32, secondary: UInt32, in c: CGContext) {
        let expansion = style.boldMM + (style.effect == .puff ? 1.2 : 0)
        let face: CGPath
        if expansion > 0 {
            let edge = path.copy(strokingWithWidth: expansion * 2, lineCap: .round, lineJoin: .round, miterLimit: 1)
            face = path.union(edge, using: .winding)
        } else { face = path }
        let box = face.boundingBoxOfPath
        Self.silhouette(face, radius: 0, color: primary, in: c)
        c.saveGState()
        c.addPath(face)
        c.clip()
        let highlights: [CGColor]?
        switch style.effect {
        case .puff: highlights = [Swatch.color(primary), Swatch.color(primary), Swatch.color(Swatch.white, alpha: 0.88), Swatch.color(primary)]
        case .bevel: highlights = [Swatch.color(Swatch.ink, alpha: 0.5), Swatch.color(primary), Swatch.color(Swatch.white, alpha: 0.72)]
        case .foil: highlights = [Swatch.color(primary), Swatch.color(Swatch.white), Swatch.color(secondary), Swatch.color(primary)]
        case .embossed: highlights = [Swatch.color(Swatch.ink, alpha: 0.72), Swatch.color(primary), Swatch.color(primary), Swatch.color(Swatch.white, alpha: 0.75)]
        default: highlights = style.gradient || style.effect == .gradient ? [Swatch.color(primary), Swatch.color(secondary)] : nil
        }
        if let highlights, let gradient = CGGradient(colorsSpace: Swatch.space, colors: highlights as CFArray, locations: nil) {
            let angle = style.gradientAngle * .pi / 180
            let dx = cos(angle) * box.width / 2, dy = sin(angle) * box.height / 2
            c.drawLinearGradient(gradient, start: .init(x: box.midX - dx, y: box.midY - dy),
                                 end: .init(x: box.midX + dx, y: box.midY + dy),
                                 options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        }
        Self.pattern(style.effect, in: box, context: c)
        c.restoreGState()
    }

    private static func quad(_ p0: CGPoint, _ c: CGPoint, _ p1: CGPoint, t: Double) -> CGPoint {
        let u: Double = 1 - t
        let a: Double = u * u, b: Double = 2 * u * t, d: Double = t * t
        let x: Double = a * p0.x + b * c.x + d * p1.x
        let y: Double = a * p0.y + b * c.y + d * p1.y
        return CGPoint(x: x, y: y)
    }

    private static func cubic(_ p0: CGPoint, _ c1: CGPoint, _ c2: CGPoint, _ p1: CGPoint, t: Double) -> CGPoint {
        let u: Double = 1 - t
        let a: Double = u * u * u, b: Double = 3 * u * u * t, c: Double = 3 * u * t * t, d: Double = t * t * t
        let x: Double = a * p0.x + b * c1.x + c * c2.x + d * p1.x
        let y: Double = a * p0.y + b * c1.y + c * c2.y + d * p1.y
        return CGPoint(x: x, y: y)
    }

    static func rhinestoneCenters(around path: CGPath, offset: Double, spacing: Double = 2.7) -> [CGPoint] {
        let edge = offset > 0
            ? path.union(path.copy(strokingWithWidth: offset * 2, lineCap: .round, lineJoin: .round, miterLimit: 1), using: .winding)
            : path
        var polylines: [[CGPoint]] = [], current: [CGPoint] = [], last = CGPoint.zero, start = CGPoint.zero
        func add(_ p: CGPoint) { current.append(p); last = p }
        edge.applyWithBlock { (element: UnsafePointer<CGPathElement>) in
            let e: CGPathElement = element.pointee
            let pts: UnsafeMutablePointer<CGPoint> = e.points
            switch e.type {
            case .moveToPoint:
                if current.count > 1 { polylines.append(current) }
                current = []; start = pts[0]; add(pts[0])
            case .addLineToPoint: add(pts[0])
            case .addQuadCurveToPoint:
                let p0: CGPoint = last, c1: CGPoint = pts[0], p1: CGPoint = pts[1]
                for i in 1...8 { add(Self.quad(p0, c1, p1, t: Double(i) / 8)) }
            case .addCurveToPoint:
                let p0: CGPoint = last, c1: CGPoint = pts[0], c2: CGPoint = pts[1], p1: CGPoint = pts[2]
                for i in 1...10 { add(Self.cubic(p0, c1, c2, p1, t: Double(i) / 10)) }
            case .closeSubpath: add(start)
            @unknown default: break
            }
        }
        if current.count > 1 { polylines.append(current) }
        var centers: [CGPoint] = []
        for line in polylines {
            var carry = 0.0
            for (a, b) in zip(line, line.dropFirst()) {
                let len = hypot(b.x - a.x, b.y - a.y)
                guard len > 0 else { continue }
                var s = carry
                while s <= len {
                    let t = s / len
                    centers.append(CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t))
                    s += spacing
                }
                carry = s - len
            }
        }
        return centers
    }

    private static func rhinestones(around path: CGPath, offset: Double, in c: CGContext) {
        let r = 1.1
        guard let gem = CGGradient(colorsSpace: Swatch.space,
                                   colors: [Swatch.color(Swatch.white), Swatch.color(0xC9D3DE), Swatch.color(0x8A96A6)] as CFArray,
                                   locations: [0, 0.55, 1]) else { return }
        for p in rhinestoneCenters(around: path, offset: offset) {
            c.saveGState()
            c.addEllipse(in: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2))
            c.clip()
            c.drawRadialGradient(gem, startCenter: CGPoint(x: p.x - r * 0.35, y: p.y + r * 0.35), startRadius: 0,
                                 endCenter: p, endRadius: r, options: [])
            c.restoreGState()
            c.setFillColor(Swatch.color(Swatch.white, alpha: 0.95))
            c.fillEllipse(in: CGRect(x: p.x - r * 0.55, y: p.y + r * 0.15, width: r * 0.4, height: r * 0.4))
        }
    }

    private static func pattern(_ effect: Effect, in box: CGRect, context c: CGContext) {
        guard [.sparkle, .glitter, .dots, .stripes, .checks].contains(effect), !box.isEmpty else { return }
        let step = max(effect == .glitter ? 2.3 : 6, max(box.width, box.height) / 115)
        let columns = Int(ceil(box.width / step)), rows = Int(ceil(box.height / step))
        let sparkle = effect == .sparkle ? Self.symbol("sparkle", hex: Swatch.white) : nil
        c.setFillColor(Swatch.color(Swatch.white, alpha: 0.62))
        for y in 0..<rows {
            for x in 0..<columns {
                let rect = CGRect(x: box.minX + Double(x) * step, y: box.minY + Double(y) * step,
                                  width: step, height: step)
                switch effect {
                case .sparkle:
                    if (x * 13 + y * 7).isMultiple(of: 9), let sparkle { c.draw(sparkle, in: rect) }
                case .glitter:
                    if (x * 29 + y * 43) % 7 < 3 { c.fillEllipse(in: rect.insetBy(dx: step * 0.27, dy: step * 0.27)) }
                case .dots: c.fillEllipse(in: rect.insetBy(dx: step * 0.29, dy: step * 0.29))
                case .stripes: if y.isMultiple(of: 2) { c.fill(rect) }
                case .checks: if (x + y).isMultiple(of: 2) { c.fill(rect) }
                default: break
                }
            }
        }
    }

    private static let symbolCache = NSCache<NSString, UIImage>()

    private static func symbol(_ name: String, hex: UInt32) -> CGImage? {
        let key = (name + "/" + String(hex)) as NSString
        if let cached = Self.symbolCache.object(forKey: key) { return cached.cgImage }
        guard let source = UIImage(systemName: name,
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 210, weight: .bold)) else { return nil }
        let colored = source.withTintColor(UIColor(cgColor: Swatch.color(hex)), renderingMode: .alwaysOriginal)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let rendered = UIGraphicsImageRenderer(size: colored.size, format: format).image { _ in
            colored.draw(at: .zero)
        }
        Self.symbolCache.countLimit = 80
        Self.symbolCache.setObject(rendered, forKey: key)
        return rendered.cgImage
    }

    private static func sticker(_ item: Sticker, work: Work, images: Images, in c: CGContext) {
        let mask: CGImage?
        if let key = item.image { mask = images[key] }
        else {
            mask = Self.symbol(item.symbol, hex: item.color)
        }
        guard let image = mask else { return }
        let cropX = Int(Double(image.width) * item.crop), cropY = Int(Double(image.height) * item.crop)
        let cropped = image.cropping(to: CGRect(x: cropX, y: cropY, width: image.width - cropX * 2,
                                                height: image.height - cropY * 2)) ?? image
        let ratio = Double(cropped.height) / Double(cropped.width)
        let rect = CGRect(x: -item.sizeMM / 2, y: -item.sizeMM * ratio / 2,
                          width: item.sizeMM, height: item.sizeMM * ratio)
        c.saveGState()
        c.translateBy(x: item.x * work.board.width, y: item.y * work.board.height)
        c.rotate(by: item.rotation * .pi / 180)
        if item.edgeMM > 0 {
            c.setFillColor(Swatch.color(item.color))
            let step = max(0.22, item.edgeMM / 7)
            let count = Int(ceil(item.edgeMM / step))
            for ring in 0...count {
                let radius = min(Double(ring) * step, item.edgeMM)
                let samples = max(1, Int(ceil(2 * .pi * radius / step)))
                for i in 0..<samples {
                    let angle = Double(i) * 2 * .pi / Double(samples)
                    c.saveGState()
                    c.clip(to: rect.offsetBy(dx: cos(angle) * radius, dy: sin(angle) * radius), mask: cropped)
                    c.fill(rect.insetBy(dx: -item.edgeMM, dy: -item.edgeMM))
                    c.restoreGState()
                }
            }
        }
        c.draw(cropped, in: rect)
        c.restoreGState()
    }
}
