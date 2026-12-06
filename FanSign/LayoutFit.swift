import CoreGraphics

struct LayoutFit: Identifiable {
    let layout: TextLayout
    let heightMM: Double
    var id: TextLayout { self.layout }

    func applying(to work: Work) -> Work {
        var copy = work
        copy.style.layout = self.layout
        copy.style.heightMM = self.heightMM
        return copy
    }

    static func choices(for work: Work) -> [Self] {
        guard work.board.usable, !work.style.hidden, !work.unfinished else { return [] }
        let layouts: [TextLayout] = work.text.count > 1 && !work.text.contains(where: \.isNewline)
            ? [.horizontal, .two, .vertical] : [.horizontal, .vertical]
        let safe = SignArtwork.boardPath(work.board, inset: 7)
        return layouts.compactMap { layout in
            var candidate = work
            candidate.style.layout = layout

            func fits(_ height: Double) -> Bool {
                candidate.style.heightMM = height
                return Self.contains(Lettering.paths(for: candidate), in: safe, rounded: work.board.shape == .fan)
            }

            let samples = Array(stride(from: 350.0, through: 5.0, by: -5.0)) + [3.0]
            var upper = 350.0
            for height in samples {
                guard !Task.isCancelled else { return nil }
                if fits(height) {
                    for refined in stride(from: upper - 0.5, to: height, by: -0.5) {
                        guard !Task.isCancelled else { return nil }
                        if fits(refined) { return Self(layout: layout, heightMM: refined) }
                    }
                    return Self(layout: layout, heightMM: height)
                }
                upper = height
            }
            return nil
        }
    }

    static func contains(_ lettering: LetterPaths, in safe: CGPath, rounded: Bool) -> Bool {
        guard !lettering.glyphs.isEmpty, safe.boundingBoxOfPath.contains(lettering.bounds) else { return false }
        if !rounded { return true }
        return lettering.glyphs.allSatisfy { glyph in
            let box = glyph.boundingBoxOfPath.insetBy(dx: -lettering.radius, dy: -lettering.radius)
            return [CGPoint(x: box.minX, y: box.minY), CGPoint(x: box.maxX, y: box.minY),
                    CGPoint(x: box.minX, y: box.maxY), CGPoint(x: box.maxX, y: box.maxY)]
                .allSatisfy { safe.contains($0) }
        }
    }
}
