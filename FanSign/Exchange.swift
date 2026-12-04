import CoreImage.CIFilterBuiltins
import CryptoKit
import ImageIO
import UniformTypeIdentifiers
import UIKit
import Vision

extension UTType {
    static let fanSign = UTType(exportedAs: "com.hgsldswk.fansign.work", conformingTo: .data)
    static let trueTypeFont = UTType(filenameExtension: "ttf") ?? .data
    static let openTypeFont = UTType(filenameExtension: "otf") ?? .data
}

enum SafeImage {
    static let maxBytes = 16_000_000
    static let maxDimension = 2048

    static func normalized(_ data: Data, removeBackground: Bool) throws -> Data {
        guard data.count <= Self.maxBytes,
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: Self.maxDimension
              ] as CFDictionary) else { throw SignError.invalid }
        guard removeBackground else { return try Output.encode(image, type: .png) }
        let request = VNGenerateForegroundInstanceMaskRequest()
        let handler = VNImageRequestHandler(cgImage: image)
        try handler.perform([request])
        guard let result = request.results?.first, !result.allInstances.isEmpty else { throw SignError.render }
        let pixelMask = try result.generateScaledMaskForImage(forInstances: result.allInstances, from: handler)
        let foreground = CIImage(cgImage: image)
        let blend = CIFilter.blendWithMask()
        blend.inputImage = foreground
        blend.backgroundImage = CIImage(color: .clear).cropped(to: foreground.extent)
        blend.maskImage = CIImage(cvPixelBuffer: pixelMask)
        guard let output = blend.outputImage,
              let cutout = CIContext().createCGImage(output, from: foreground.extent, format: .RGBA8, colorSpace: Swatch.space)
        else { throw SignError.render }
        return try Output.encode(cutout, type: .png)
    }

    static func decode(_ data: Data) -> CGImage? {
        guard data.count <= Self.maxBytes,
              let src = CGImageSourceCreateWithData(data as CFData, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [String: Any],
              let w = props[kCGImagePropertyPixelWidth as String] as? Int,
              let h = props[kCGImagePropertyPixelHeight as String] as? Int,
              (1...Self.maxDimension).contains(w), (1...Self.maxDimension).contains(h)
        else { return nil }
        return CGImageSourceCreateImageAtIndex(src, 0, nil)
    }
}

struct SharedWork: Codable {
    var version = 1
    var kind: LibraryKind
    var work: Work
    var images: [String: Data] = [:]

    func sanitized() throws -> Self {
        guard self.version == 1, self.work.board.usable,
              self.work.text.count <= 144, self.work.text.utf8.count <= 850,
              self.work.title.count <= 80, self.work.title.utf8.count <= 500,
              Self.clean(self.work.title), Self.clean(self.work.text), Self.valid(self.work.style),
              [self.work.board.background].allSatisfy({ $0 <= 0xFFFFFF }),
              self.work.scrollSpeed.isFinite, (0.25...4).contains(self.work.scrollSpeed),
              self.images.count <= 24, self.work.stickers.count <= 24,
              self.images.values.reduce(0, { $0 + $1.count }) <= 24_000_000
        else { throw SignError.invalid }

        var result = self
        result.work.event = ""
        result.work.cursor = nil
        result.work.favorite = false
        result.work.approvals = []
        var normalized: [String: Data] = [:]
        for item in self.work.stickers {
            guard item.color <= 0xFFFFFF, Self.range(item.x, -1...2), Self.range(item.y, -1...2),
                  Self.range(item.sizeMM, 1...500), Self.range(item.edgeMM, 0...10),
                  Self.range(item.rotation, -360...360), Self.range(item.crop, 0...0.44) else { throw SignError.invalid }
            if let name = item.image {
                guard let data = self.images[name], name == Self.hash(data), let image = SafeImage.decode(data)
                else { throw SignError.invalid }
                if normalized[name] == nil { normalized[name] = try Output.encode(image, type: .png) }
            } else if !Sticker.symbols.contains(item.symbol) { throw SignError.invalid }
        }
        let replacements = normalized.mapValues { Self.hash($0) }
        for i in result.work.stickers.indices {
            if let name = result.work.stickers[i].image { result.work.stickers[i].image = replacements[name] }
        }
        result.images = [:]
        for (key, data) in normalized {
            if let destination = replacements[key] { result.images[destination] = data }
        }
        return result
    }

    static func valid(_ style: LetterStyle) -> Bool {
        style.font.utf8.count <= 95 && style.font.utf8.allSatisfy {
            (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || [32, 45, 46, 95].contains($0)
        } && !style.font.isEmpty &&
        style.fill <= 0xFFFFFF && style.second <= 0xFFFFFF && style.outlines.count <= 120 &&
        style.outlines.allSatisfy { $0.color <= 0xFFFFFF && Self.range($0.mm, 0.1...30) } &&
        style.outlines.reduce(0, { $0 + $1.mm }) <= 350 &&
        Self.range(style.heightMM, 3...350) && Self.range(style.spacingMM, -20...30) &&
        Self.range(style.rotation, -360...360) && Self.range(style.xMM, -1200...1200) &&
        Self.range(style.yMM, -1200...1200) && Self.range(style.boldMM, 0...8) &&
        Self.range(style.gradientAngle, -360...360) && style.glyphs.count <= 144 &&
        Set(style.glyphs.map(\.index)).count == style.glyphs.count &&
        style.glyphs.allSatisfy {
            (0..<144).contains($0.index) && Self.range($0.xMM, -300...300) && Self.range($0.yMM, -300...300) &&
            Self.range($0.rotation, -360...360) && Self.range($0.scale, 0.2...3)
        }
    }

    private static func range(_ value: Double, _ range: ClosedRange<Double>) -> Bool {
        value.isFinite && range.contains(value)
    }

    private static func clean(_ value: String) -> Bool {
        value.unicodeScalars.allSatisfy { $0 == "\n" || !CharacterSet.controlCharacters.contains($0) }
    }

    static func hash(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", Int($0)) }.joined()
    }

    static func encoder() -> JSONEncoder {
        let value = JSONEncoder()
        value.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return value
    }

    func identity() throws -> String {
        var canonical = self
        let zero = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0))
        canonical.work.id = zero
        canonical.work.modified = Date(timeIntervalSince1970: 0)
        for i in canonical.work.stickers.indices { canonical.work.stickers[i].id = zero }
        return Self.hash(try Self.encoder().encode(canonical))
    }

    func data() throws -> Data {
        var payload = self
        payload.work.approvals = []; payload.work.event = ""; payload.work.cursor = nil
        payload.work.favorite = false
        return try Self.encoder().encode(payload)
    }

    static func read(_ data: Data) throws -> Self {
        guard data.count <= 34_000_000 else { throw SignError.tooLarge }
        return try JSONDecoder().decode(Self.self, from: data).sanitized()
    }
}

enum StyleCode {
    static let prefix = "FS1:"
    static let maxLength = 300

    static func encode(_ payload: SharedWork) -> String? {
        let work = payload.work
        let style = work.style
        guard work.stickers.isEmpty, payload.images.isEmpty, style.glyphs.isEmpty,
              work.board.usable, SharedWork.valid(style), style.outlines.count <= 8,
              ![work.text, style.font].contains(where: { $0.contains("|") }),
              let kind = LibraryKind.allCases.firstIndex(of: payload.kind),
              let layout = TextLayout.allCases.firstIndex(of: style.layout),
              let effect = Effect.allCases.firstIndex(of: style.effect) else { return nil }
        let flags = (style.separate ? 1 : 0) | (style.gradient ? 2 : 0) | (style.hidden ? 4 : 0) | (work.safeColors ? 8 : 0)
        let compactText = [String(kind), String(layout), String(effect), String(flags), style.font,
                           String(style.fill, radix: 16), String(style.second, radix: 16),
                           [style.heightMM, style.spacingMM, style.boldMM, style.gradientAngle,
                            style.xMM, style.yMM, style.rotation].map { String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), $0) }.joined(separator: ","),
                           style.outlines.map { String($0.color, radix: 16) + ":" + String($0.mm) }.joined(separator: ","),
                           String(WorkShapeCode.value(work.board.shape)), String(work.board.background, radix: 16),
                           String(work.board.width), String(work.board.height), work.text].joined(separator: "|")
        let data = Data(compactText.utf8)
        let checksum = Data(SHA256.hash(data: data).prefix(4))
        let code = Self.prefix + (checksum + data).base64EncodedString().replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
        return code.count <= Self.maxLength ? code : nil
    }

    static func decode(_ code: String) throws -> SharedWork {
        guard code.utf8.count <= Self.maxLength, code.hasPrefix(Self.prefix) else { throw SignError.invalid }
        let token = code.dropFirst(Self.prefix.count)
        guard token.utf8.allSatisfy({
            (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || [45, 95].contains($0)
        }) else { throw SignError.invalid }
        var base = token.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        base += String(repeating: "=", count: (4 - base.count % 4) % 4)
        guard let data = Data(base64Encoded: base), data.count > 4 else { throw SignError.invalid }
        let raw = Data(data.dropFirst(4))
        guard data.prefix(4).elementsEqual(SHA256.hash(data: raw).prefix(4)),
              let source = String(data: raw, encoding: .utf8) else { throw SignError.invalid }
        let f = source.components(separatedBy: "|")
        guard f.count == 14,
              let kind = Self.option(f[0], LibraryKind.allCases), let layout = Self.option(f[1], TextLayout.allCases),
              let effect = Self.option(f[2], Effect.allCases), let flags = Int(f[3]), (0...15).contains(flags),
              let fill = UInt32(f[5], radix: 16), let second = UInt32(f[6], radix: 16),
              let shape = Self.option(f[9], BoardShape.allCases), let bg = UInt32(f[10], radix: 16),
              let w = Double(f[11]), let h = Double(f[12]) else { throw SignError.invalid }
        let rawNumbers = f[7].components(separatedBy: ",")
        let numbers = rawNumbers.compactMap(Double.init)
        guard rawNumbers.count == 7, numbers.count == 7 else { throw SignError.invalid }
        let parts = f[8].isEmpty ? [] : f[8].components(separatedBy: ",")
        guard parts.count <= 8 else { throw SignError.invalid }
        let outlines: [Outline] = try parts.map {
            let fields = $0.components(separatedBy: ":")
            guard fields.count == 2, let color = UInt32(fields[0], radix: 16),
                  let width = Double(fields[1]) else { throw SignError.invalid }
            return Outline(color: color, mm: width)
        }
        var work = Work()
        work.text = f[13]
        work.safeColors = flags & 8 != 0
        work.board = Board(width: w, height: h, shape: shape, background: bg)
        work.style = LetterStyle(font: f[4], fill: fill, second: second, effect: effect, outlines: outlines,
                                 separate: flags & 1 != 0, layout: layout, heightMM: numbers[0],
                                 spacingMM: numbers[1], rotation: numbers[6], xMM: numbers[4], yMM: numbers[5],
                                 gradient: flags & 2 != 0, gradientAngle: numbers[3], boldMM: numbers[2],
                                 glyphs: [], hidden: flags & 4 != 0)
        return try SharedWork(kind: kind, work: work).sanitized()
    }

    private static func option<T>(_ raw: String, _ values: [T]) -> T? {
        guard let number = Int(raw), values.indices.contains(number) else { return nil }
        return values[number]
    }

    private enum WorkShapeCode {
        static func value(_ shape: BoardShape) -> Int { BoardShape.allCases.firstIndex(of: shape) ?? 0 }
    }
}

enum ShareArtwork {
    static let tags = "#うちわ文字 #ファンサうちわ"
    static var storeURL: URL? {
        guard let value = Bundle.main.object(forInfoDictionaryKey: "APP_STORE_ID") as? String,
              !value.isEmpty, value.utf8.allSatisfy({ (48...57).contains($0) }), (UInt64(value) ?? 0) > 0
        else { return nil }
        return URL(string: "https://apps.apple.com/app/id" + value)
    }

    static func qr(_ value: String) -> CGImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(value.utf8)
        filter.correctionLevel = "M"
        guard let image = filter.outputImage else { return nil }
        return CIContext().createCGImage(image, from: image.extent)
    }

    static func card(_ work: Work, images: SignArtwork.Images, label: String,
                     includeCode: Bool, importCode: String? = nil) throws -> Data {
        let image = try Output.bitmap(size: CGSize(width: 1080, height: 1440), scale: 1) { c in
            let outer = CGRect(x: 0, y: 0, width: 1080, height: 1440)
            c.setFillColor(Swatch.color(Swatch.cream))
            c.fill(outer)
            if let gradient = CGGradient(colorsSpace: Swatch.space,
                colors: [Swatch.color(Swatch.rose), Swatch.color(Swatch.cream)] as CFArray, locations: nil) {
                c.drawLinearGradient(gradient, start: .init(x: 0, y: 1440), end: .init(x: 1080, y: 0), options: [])
            }
            c.setFillColor(Swatch.color(Swatch.cream))
            c.addPath(CGPath(roundedRect: outer.insetBy(dx: 31, dy: 31), cornerWidth: 34, cornerHeight: 34, transform: nil))
            c.fillPath()
            let area = CGRect(x: 75, y: 275, width: 930, height: 940)
            let scale = min(area.width / work.board.width, area.height / work.board.height)
            c.saveGState()
            c.translateBy(x: area.midX - work.board.width * scale / 2, y: area.midY - work.board.height * scale / 2)
            c.scaleBy(x: scale, y: scale)
            SignArtwork.draw(work, in: c, images: images)
            c.restoreGState()
            Output.label(label, at: .init(x: 75, y: 1285), size: 44, in: c)
            Output.label(Self.tags, at: .init(x: 75, y: 85), size: 32, in: c)
            if includeCode {
                let codes = [Self.storeURL.map { ($0.absoluteString, "share.download".localized) },
                             importCode.map { ($0, "share.readStyle".localized) }].compactMap { $0 }
                for (i, pair) in codes.enumerated() {
                    guard let qr = Self.qr(pair.0) else { continue }
                    let left = 823 - Double(i) * 220
                    c.setFillColor(Swatch.color(Swatch.white))
                    c.fill(CGRect(x: left, y: 130, width: 180, height: 180))
                    c.interpolationQuality = .none
                    c.draw(qr, in: CGRect(x: left + 15, y: 145, width: 150, height: 150))
                    Output.label(pair.1, at: .init(x: left, y: 105), size: 18, in: c)
                }
            }
        }
        return try Output.encode(image, type: .png)
    }
}
