import Foundation
import CoreGraphics

extension String {
    var localized: String { NSLocalizedString(self, comment: "") }
}

enum SignError: LocalizedError, Equatable {
    case file, invalid, premium, photos, camera, render, tooLarge
    var errorDescription: String? {
        switch self {
        case .file: "error.file".localized
        case .invalid: "error.invalid".localized
        case .premium: "error.premium".localized
        case .photos: "state.photos".localized
        case .camera: "error.camera".localized
        case .render: "error.render".localized
        case .tooLarge: "error.large".localized
        }
    }
}

enum Swatch {
    static let rose: UInt32 = 0xEC2C64
    static let ink: UInt32 = 0x121212
    static let cream: UInt32 = 0xFFF8F3
    static let gold: UInt32 = 0xF5C342
    static let cyan: UInt32 = 0x3CC8C8
    static let white: UInt32 = 0xFFFFFF
    static let standard = [rose, gold, cyan, ink, white, 0x178042, 0x1457AE, 0xA62936]
    static let space = CGColorSpace(name: CGColorSpace.sRGB)!
    static func color(_ hex: UInt32, alpha: CGFloat = 1) -> CGColor {
        CGColor(colorSpace: Self.space, components: [
            CGFloat((hex >> 16) & 255) / 255, CGFloat((hex >> 8) & 255) / 255,
            CGFloat(hex & 255) / 255, alpha
        ])!
    }
    static func luminance(_ hex: UInt32) -> Double {
        let values = [16, 8, 0].map { Double((hex >> $0) & 255) / 255 }
        let linear = values.map { $0 <= 0.04045 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4) }
        return zip(linear, [0.2126, 0.7152, 0.0722]).reduce(0) { $0 + $1.0 * $1.1 }
    }
    static func contrast(_ a: UInt32, _ b: UInt32) -> Double {
        let x = Self.luminance(a), y = Self.luminance(b)
        return (max(x, y) + 0.05) / (min(x, y) + 0.05)
    }
}

enum TextLayout: String, CaseIterable, Codable {
    case horizontal, vertical, two, arc, wave, zigzag
    var key: String { "layout." + self.rawValue }
}

enum Effect: String, CaseIterable, Codable {
    case outline, puff, neon, sparkle, embossed, bevel, glitter, foil, dots, stripes, checks, gradient, shadow
    case rhinestone
    var capability: Capability? {
        switch self {
        case .outline: nil
        case .puff: .puff
        case .neon: .neon
        case .sparkle, .rhinestone: .sparkle
        case .gradient: .gradient
        default: .texture
        }
    }
    var key: String { "effect." + self.rawValue }
}

enum Capability: String, CaseIterable, Codable, Hashable {
    case puff, neon, sparkle, texture, gradient, outlines, contours, image, phrases, styles, palettes, stickers, templates, batch
    var key: String { "cap." + self.rawValue }
}

struct Outline: Codable, Equatable {
    var color: UInt32
    var mm: Double

    static func radii(_ layers: [Self]) -> [Double] {
        var total = 0.0
        return layers.map { total += $0.mm; return total }
    }
}

struct GlyphAdjustment: Codable, Equatable {
    var index: Int
    var xMM: Double = 0
    var yMM: Double = 0
    var scale: Double = 1
    var rotation: Double = 0
}

struct LetterStyle: Codable, Equatable {
    var font = "HiraginoSans-W8"
    var fill = Swatch.rose
    var second = Swatch.gold
    var effect = Effect.outline
    var outlines: [Outline] = [.init(color: Swatch.white, mm: 2), .init(color: Swatch.gold, mm: 4)]
    var separate = false
    var layout = TextLayout.two
    var heightMM = 65.0
    var spacingMM = 1.0
    var rotation = 0.0
    var xMM = 0.0
    var yMM = 0.0
    var gradient = false
    var gradientAngle = 90.0
    var boldMM = 0.0
    var glyphs: [GlyphAdjustment] = []
    var hidden = false

    func fingerprint(_ capability: Capability) -> String? {
        switch capability {
        case .puff, .neon, .sparkle, .texture:
            return self.effect.capability == capability ? self.effect.rawValue : nil
        case .gradient:
            return self.gradient || self.effect == .gradient ? "\(self.fill)/\(self.second)/\(self.gradientAngle)" : nil
        case .outlines:
            guard self.outlines.count > 2 else { return nil }
            return self.outlines.map { "\($0.color)/\($0.mm)" }.joined(separator: ";") + "/\(self.separate)"
        case .contours:
            return self.boldMM == 0 && self.glyphs.isEmpty ? nil : "\(self.boldMM)/\(self.glyphs)"
        default: return nil
        }
    }
}

enum BoardShape: String, CaseIterable, Codable { case fan, rectangle, letters }

struct Board: Codable, Equatable {
    var width = 295.0
    var height = 285.0
    var shape = BoardShape.fan
    var background = Swatch.ink
    var size: CGSize { CGSize(width: self.width, height: self.height) }
    var usable: Bool {
        self.width.isFinite && self.height.isFinite && (15...1200).contains(self.width) && (15...1200).contains(self.height)
    }
    static let presets: [(BoardShape, Double, Double)] =
        [( .fan, 295, 285), (.fan, 240, 220), (.fan, 180, 165), (.fan, 140, 125), (.fan, 110, 100),
         (.rectangle, 300, 200), (.rectangle, 285, 100), (.rectangle, 270, 150), (.rectangle, 240, 160),
         (.rectangle, 180, 120), (.rectangle, 150, 100), (.rectangle, 100, 70)]
}

enum Paper: String, CaseIterable, Codable {
    case a4, a3, b4, b5, l, twoL, letter, tileA4, tileB4, tileLetter
    var size: CGSize {
        switch self {
        case .a3: CGSize(width: 420, height: 297)
        case .a4, .tileA4: CGSize(width: 297, height: 210)
        case .b4, .tileB4: CGSize(width: 364, height: 257)
        case .b5: CGSize(width: 257, height: 182)
        case .l: CGSize(width: 127, height: 89)
        case .twoL: CGSize(width: 178, height: 127)
        case .letter, .tileLetter: CGSize(width: 279.4, height: 215.9)
        }
    }
    var photo: Bool { self == .l || self == .twoL }
    var label: String { ("paper." + self.rawValue).localized }
}

enum Store: String, CaseIterable, Codable {
    case seven, family, lawson
    var key: String { "store." + self.rawValue }
    var instructions: String { (self.key + ".instructions").localized }
    func margin(on paper: Paper) -> Double { paper.photo ? (self == .seven ? 5 : 6) : 5 }
}

enum ScreenMode: String, CaseIterable, Codable {
    case still, dots, scroll, cycle, stars, hearts, confetti, pulse
}

struct Sticker: Codable, Equatable, Identifiable {
    var id = UUID()
    var symbol = "star.fill"
    var image: String?
    var color = Swatch.gold
    var x = 0.82
    var y = 0.75
    var sizeMM = 20.0
    var edgeMM = 0.0
    var rotation = 0.0
    var hidden = false
    var crop = 0.0

    static let symbols = [
        "star.fill", "sparkle", "heart.fill", "moon.fill", "sun.max.fill", "bolt.fill", "music.note", "bell.fill",
        "hand.wave.fill", "hand.thumbsup.fill", "hand.point.up.left.fill", "hands.clap.fill", "party.popper.fill",
        "gift.fill", "crown.fill", "diamond.fill", "circle.fill", "triangle.fill", "seal.fill", "flower.fill",
        "leaf.fill", "flame.fill", "cloud.fill", "snowflake", "drop.fill", "balloon.fill", "ribbon", "flag.fill",
        "pawprint.fill", "bird.fill", "cat.fill", "dog.fill", "hare.fill", "butterfly.fill", "smiley.fill", "checkmark.seal.fill"
    ]
}

struct Work: Codable, Equatable, Identifiable {
    var id = UUID()
    var title = ""
    var text = "指さして"
    var style = LetterStyle()
    var board = Board()
    var stickers: [Sticker] = []
    var paper = Paper.a3
    var store = Store.seven
    var landscapePaper = true
    var cropMarks = true
    var inkSaver = true
    var safeColors = false
    var screenMode = ScreenMode.still
    var landscapeScreen = true
    var mirrored = false
    var scrollSpeed = 1.0
    var phoneLayout = TextLayout.two
    var event = ""
    var favorite = false
    var cursor: Int?
    var modified = Date()
    var approvals: Set<String> = []
    var name: String { self.title.isEmpty ? self.text : self.title }
    var unfinished: Bool { self.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    func fingerprint(_ capability: Capability) -> String? {
        if capability == .image {
            let images = self.stickers.filter { $0.image != nil }
            return images.isEmpty ? nil : images.map {
                "\($0.image ?? "")/\($0.edgeMM)/\($0.color)/\($0.crop)"
            }.joined(separator: ";")
        }
        return self.style.fingerprint(capability)
    }

    mutating func approve(_ capability: Capability) {
        if let key = self.fingerprint(capability) { self.approvals.insert(capability.rawValue + ":" + key) }
    }

    func approved(_ capability: Capability) -> Bool {
        guard let key = self.fingerprint(capability) else { return true }
        return self.approvals.contains(capability.rawValue + ":" + key)
    }
}

enum LibraryKind: String, Codable, CaseIterable {
    case phrase, palette, sticker, style, template
    var capability: Capability {
        switch self {
        case .phrase: .phrases
        case .style: .styles
        case .palette: .palettes
        case .sticker: .stickers
        case .template: .templates
        }
    }
    var key: String { "library." + self.rawValue }
}

struct LibraryItem: Codable, Equatable, Identifiable {
    var id = UUID()
    var kind: LibraryKind
    var work: Work
    var name: String { self.work.name }
}

enum PhraseBook {
    static let groups: [[String]] = {
        guard let url = Bundle.main.url(forResource: "Phrases", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let groups = try? JSONDecoder().decode([[String]].self, from: data) else { return [] }
        return groups
    }()
    static let featured = ["指さして", "ピースして", "投げキッスして", "手を振って"]
}
