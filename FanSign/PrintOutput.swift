import CoreText
import ImageIO
import UIKit
import UniformTypeIdentifiers

enum Physical {
    static let pointsPerMM = 72.0 / 25.4
    static let pixelsPerMM = 300.0 / 25.4
    static func pixels(_ mm: CGFloat) -> Int { Int((mm * Self.pixelsPerMM).rounded()) }
}

struct PagePlan {
    struct Tile {
        let number: Int
        let window: CGRect
        let origin: CGPoint
        let markers: [CGPoint]
    }

    let paper: CGSize
    let margin: CGFloat
    let safe: CGRect
    let tiles: [Tile]
    let columns: Int
    let rows: Int
    static let overlap: CGFloat = 10

    init(work: Work, content: CGRect? = nil) {
        let size = work.paper.size
        let sheet = work.landscapePaper ? size : CGSize(width: size.height, height: size.width)
        let margin = work.store.margin(on: work.paper)
        let safe = CGRect(origin: .zero, size: sheet).insetBy(dx: margin, dy: margin)
        self.paper = sheet
        self.margin = margin
        self.safe = safe

        let bounds = content ?? CGRect(origin: .zero, size: work.board.size)
        guard work.board.usable, !bounds.isEmpty, !bounds.isInfinite, bounds.width <= 3200, bounds.height <= 3200 else {
            self.tiles = []; self.columns = 0; self.rows = 0
            return
        }
        let stepX = safe.width - Self.overlap, stepY = safe.height - Self.overlap
        let columns = max(1, Int(ceil((bounds.width - Self.overlap - 0.00001) / stepX)))
        let rows = max(1, Int(ceil((bounds.height - Self.overlap - 0.00001) / stepY)))
        self.columns = columns
        self.rows = rows
        guard columns * rows <= 144 else { self.tiles = []; return }
        let shiftX = columns == 1 ? (safe.width - bounds.width) / 2 : 0
        let shiftY = rows == 1 ? (safe.height - bounds.height) / 2 : 0
        var tiles: [Tile] = []
        for row in 0..<rows {
            for column in 0..<columns {
                let x = bounds.minX + Double(column) * stepX - shiftX
                let y = bounds.minY + Double(rows - 1 - row) * stepY - shiftY
                let window = CGRect(x: x, y: y, width: safe.width, height: safe.height)
                var marks: [CGPoint] = []
                for seam in [column > 0 ? safe.minX + Self.overlap / 2 : nil,
                             column + 1 < columns ? safe.maxX - Self.overlap / 2 : nil].compactMap({ $0 }) {
                    marks += [.init(x: seam, y: margin / 2), .init(x: seam, y: sheet.height - margin / 2)]
                }
                for seam in [row > 0 ? safe.maxY - Self.overlap / 2 : nil,
                             row + 1 < rows ? safe.minY + Self.overlap / 2 : nil].compactMap({ $0 }) {
                    marks += [.init(x: margin / 2, y: seam), .init(x: sheet.width - margin / 2, y: seam)]
                }
                tiles.append(.init(number: tiles.count + 1, window: window,
                                   origin: .init(x: safe.minX - x, y: safe.minY - y), markers: marks))
            }
        }
        self.tiles = tiles
    }
}

enum ColorProof {
    static func safe(_ hex: UInt32, store: Store, paper: Paper) -> UInt32 {
        if hex == Swatch.gold { return paper.photo ? 0xE1A729 : 0xD59B28 }
        if hex == Swatch.rose { return store == .seven ? 0xBA3155 : 0xC23858 }
        if hex == Swatch.cyan { return paper.photo ? 0x188C93 : 0x247C83 }
        return hex
    }
}

enum Output {
    static func bounds(_ work: Work, paths: LetterPaths, images: SignArtwork.Images = [:]) -> CGRect {
        var bounds = work.board.shape != .letters || paths.bounds.isEmpty
            ? CGRect(origin: .zero, size: work.board.size).union(paths.bounds.isEmpty ? .null : paths.bounds)
            : paths.bounds
        for sticker in work.stickers where !sticker.hidden {
            var height = sticker.sizeMM
            if let id = sticker.image, let image = images[id] {
                height *= Double(image.height) / Double(image.width)
            }
            let radius = hypot(sticker.sizeMM, height) / 2 + sticker.edgeMM
            let rect = CGRect(x: sticker.x * work.board.width - radius, y: sticker.y * work.board.height - radius,
                              width: radius * 2, height: radius * 2)
            bounds = bounds.union(rect)
        }
        return bounds
    }

    static func makePDF(work: Work, images: SignArtwork.Images = [:], swatches: Bool = false) throws -> Data {
        let paths = Lettering.paths(for: work)
        let plan = PagePlan(work: work, content: Self.bounds(work, paths: paths, images: images))
        guard !plan.tiles.isEmpty || swatches else { throw SignError.tooLarge }
        let bytes = NSMutableData()
        let scale = Physical.pointsPerMM
        var media = CGRect(x: 0, y: 0, width: plan.paper.width * scale, height: plan.paper.height * scale)
        guard let destination = CGDataConsumer(data: bytes),
              let pdf = CGContext(consumer: destination, mediaBox: &media, nil) else { throw SignError.render }
        if swatches {
            pdf.beginPDFPage(nil)
            pdf.scaleBy(x: scale, y: scale)
            Self.testStrip(work, in: pdf)
            pdf.endPDFPage()
        } else {
            for tile in plan.tiles {
                try autoreleasepool {
                    pdf.beginPDFPage(nil)
                    pdf.scaleBy(x: scale, y: scale)
                    try Self.page(work, plan: plan, tile: tile, paths: paths, images: images, in: pdf, rasterize: work.style.effect == .neon)
                    pdf.endPDFPage()
                }
            }
        }
        pdf.closePDF()
        guard bytes.length > 0 else { throw SignError.render }
        return bytes as Data
    }

    static func page(_ work: Work, plan: PagePlan, tile: PagePlan.Tile, paths: LetterPaths,
                     images: SignArtwork.Images, in c: CGContext, rasterize: Bool = false,
                     clear: Bool = false, guides: Bool = false) throws {
        if !clear {
            c.setFillColor(Swatch.color(Swatch.white))
            c.fill(CGRect(origin: .zero, size: plan.paper))
        }
        c.saveGState()
        c.clip(to: plan.safe)
        if rasterize {
            let art = try Self.bitmap(size: plan.safe.size, scale: Physical.pixelsPerMM) { layer in
                layer.translateBy(x: -tile.window.minX, y: -tile.window.minY)
                SignArtwork.draw(work, in: layer, paths: paths, images: images)
            }
            c.draw(art, in: plan.safe)
        } else {
            c.translateBy(x: tile.origin.x, y: tile.origin.y)
            SignArtwork.draw(work, in: c, paths: paths, images: images)
        }
        c.restoreGState()

        c.saveGState()
        c.setStrokeColor(Swatch.color(0x786A70))
        c.setLineWidth(0.18)
        if work.cropMarks && work.board.shape != .letters {
            c.saveGState()
            c.clip(to: plan.safe.insetBy(dx: -0.35, dy: -0.35))
            c.translateBy(x: tile.origin.x, y: tile.origin.y)
            c.setLineDash(phase: 0, lengths: [2, 1.5])
            c.addPath(SignArtwork.boardPath(work.board))
            c.strokePath()
            c.restoreGState()
        }
        if guides {
            c.setLineDash(phase: 0, lengths: [2, 1.5])
            c.stroke(plan.safe)
            c.setLineDash(phase: 0, lengths: [])
        }
        let y = max(1.5, plan.margin / 2)
        let x0 = plan.margin + 4
        c.move(to: .init(x: x0, y: y))
        c.addLine(to: .init(x: x0 + 50, y: y))
        for index in 0...5 {
            let x = x0 + Double(index) * 10
            c.move(to: .init(x: x, y: y - 0.8))
            c.addLine(to: .init(x: x, y: y + 0.8))
        }
        c.strokePath()
        Self.label("50 mm", at: .init(x: x0 + 52, y: y - 0.6), size: 2, in: c)
        if plan.tiles.count > 1 {
            Self.label("\(tile.number) / \(plan.tiles.count)", at: .init(x: plan.paper.width - 24, y: y), size: 2.2, in: c)
        }
        for point in tile.markers {
            for offset in [CGPoint(x: 1.25, y: 0), CGPoint(x: 0, y: 1.25)] {
                c.move(to: .init(x: point.x - offset.x, y: point.y - offset.y))
                c.addLine(to: .init(x: point.x + offset.x, y: point.y + offset.y))
            }
        }
        c.strokePath()
        c.restoreGState()
    }

    static func pageImage(work: Work, plan: PagePlan, tile: PagePlan.Tile, paths: LetterPaths,
                          images: SignArtwork.Images, jpeg: Bool) throws -> Data {
        let image = try Self.bitmap(size: plan.paper, scale: Physical.pixelsPerMM) { c in
            try Self.page(work, plan: plan, tile: tile, paths: paths, images: images, in: c, clear: !jpeg)
        }
        return try Self.encode(image, type: jpeg ? .jpeg : .png, dpi: 300)
    }

    static func bitmap(size: CGSize, scale: CGFloat, draw: (CGContext) throws -> Void) throws -> CGImage {
        guard size.width.isFinite, size.height.isFinite, size.width > 0, size.height > 0,
              size.width * scale <= 7000, size.height * scale <= 7000 else { throw SignError.tooLarge }
        let w = Int((size.width * scale).rounded()), h = Int((size.height * scale).rounded())
        guard w > 0, h > 0, w * h <= 26_000_000,
              let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                space: Swatch.space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            throw SignError.render
        }
        c.scaleBy(x: scale, y: scale)
        try draw(c)
        guard let image = c.makeImage() else { throw SignError.render }
        return image
    }

    static func encode(_ image: CGImage, type: UTType, dpi: Int? = nil) throws -> Data {
        let bytes = NSMutableData()
        guard let writer = CGImageDestinationCreateWithData(bytes, type.identifier as CFString, 1, nil) else { throw SignError.render }
        var properties: [String: Any] = [:]
        if type == .jpeg { properties[kCGImageDestinationLossyCompressionQuality as String] = 0.94 }
        if let dpi {
            properties[kCGImagePropertyDPIWidth as String] = dpi
            properties[kCGImagePropertyDPIHeight as String] = dpi
        }
        CGImageDestinationAddImage(writer, image, properties as CFDictionary)
        guard CGImageDestinationFinalize(writer) else { throw SignError.render }
        return bytes as Data
    }

    static func label(_ text: String, at p: CGPoint, size: Double, in c: CGContext, color: UInt32 = Swatch.ink) {
        let font = CTFontCreateUIFontForLanguage(.system, size, nil)
            ?? CTFontCreateWithName("Helvetica" as CFString, size, nil)
        let value = NSAttributedString(string: text, attributes: [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): Swatch.color(color)
        ])
        c.textMatrix = .identity
        c.textPosition = p
        CTLineDraw(CTLineCreateWithAttributedString(value), c)
    }

    private static func testStrip(_ work: Work, in c: CGContext) {
        Self.label("color.estimate".localized, at: .init(x: 8, y: 8), size: 3, in: c)
        for (i, color) in [work.style.fill, work.style.second, Swatch.gold, Swatch.cyan].enumerated() {
            let x = 8 + Double(i) * 24
            for (j, hex) in [color, ColorProof.safe(color, store: work.store, paper: work.paper)].enumerated() {
                c.setFillColor(Swatch.color(hex))
                c.fill(CGRect(x: x, y: 15 + Double(j) * 14, width: 20, height: 12))
            }
        }
    }
}
