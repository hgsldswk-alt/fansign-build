import SwiftUI

let rose = Color(cgColor: Swatch.color(Swatch.rose))
let ink = Color(cgColor: Swatch.color(Swatch.ink))
let warm = Color(cgColor: Swatch.color(Swatch.cream))
let gold = Color(cgColor: Swatch.color(Swatch.gold))
let cyan = Color(cgColor: Swatch.color(Swatch.cyan))
let berry = Color(cgColor: Swatch.color(0xA61943))
let blush = Color(cgColor: Swatch.color(0xFFE5ED))
let stagePink = Color(cgColor: Swatch.color(0xF9ECF1))

enum ActionTone { case primary, soft, dark }

struct SignAction: View {
    let key: String
    let id: String
    var icon: String? = nil
    var tone = ActionTone.primary
    let action: () -> Void

    var body: some View {
        Button(action: self.action) {
            HStack(spacing: 7) {
                if let icon { Image(systemName: icon) }
                Text(self.key.localized).lineLimit(2).minimumScaleFactor(0.72)
            }
            .font(.system(size: self.tone == .soft ? 14 : 17, weight: .heavy))
            .foregroundStyle(self.tone == .soft ? berry : .white)
            .frame(maxWidth: .infinity, minHeight: 52)
            .padding(.horizontal, 5)
            .background(self.tone == .primary ? rose : self.tone == .soft ? blush : ink,
                        in: RoundedRectangle(cornerRadius: 14))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(self.id)
    }
}

struct ToolButton: View {
    let icon: String
    let key: String
    let id: String
    var dark = false
    let action: () -> Void

    var body: some View {
        Button(action: self.action) {
            Image(systemName: self.icon)
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(self.dark ? .white : ink)
                .frame(width: 44, height: 44)
                .background(self.dark ? .white.opacity(0.13) : .white, in: RoundedRectangle(cornerRadius: 13))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(self.key.localized)
        .accessibilityIdentifier(self.id)
    }
}

struct Pill: View {
    let title: String
    var active = false
    var dark = false

    var body: some View {
        Text(self.title).font(.caption.weight(.bold)).lineLimit(1).minimumScaleFactor(0.65)
            .padding(.horizontal, 8).padding(.vertical, 5)
            .foregroundStyle(self.active ? (self.dark ? ink : berry) : (self.dark ? .white : ink))
            .background(self.active ? (self.dark ? gold : blush) : (self.dark ? .white.opacity(0.13) : .white),
                        in: Capsule())
    }
}

struct PillButton: View {
    let title: String
    let id: String
    var selected = false
    var dark = false
    let action: () -> Void

    var body: some View {
        Button(action: self.action) {
            Pill(title: self.title, active: self.selected, dark: self.dark)
                .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(self.id)
        .accessibilityAddTraits(self.selected ? .isSelected : [])
    }
}

struct MarkerIcon: View {
    let name: String
    var color = rose
    var body: some View {
        Image(systemName: self.name)
            .font(.system(size: 17, weight: .bold))
            .foregroundStyle(self.color == rose ? berry : ink)
            .frame(width: 37, height: 37)
            .background(self.color.opacity(0.30), in: RoundedRectangle(cornerRadius: 11))
            .accessibilityHidden(true)
    }
}

struct CardRow: View {
    let title: String
    var detail = ""
    let icon: String
    var color = rose
    var pill: String? = nil

    var body: some View {
        HStack(spacing: 9) {
            MarkerIcon(name: self.icon, color: self.color)
            VStack(alignment: .leading, spacing: 3) {
                Text(self.title).font(.subheadline.weight(.heavy)).foregroundStyle(ink)
                if !self.detail.isEmpty { Text(self.detail).font(.caption).foregroundStyle(.secondary) }
            }.frame(maxWidth: .infinity, alignment: .leading)
            if let pill { Pill(title: pill) }
        }
        .frame(minHeight: 44)
        .padding(8)
        .signCard()
    }
}

extension View {
    func signCard() -> some View {
        self.background(.white, in: RoundedRectangle(cornerRadius: 17))
            .shadow(color: ink.opacity(0.07), radius: 10, x: 0, y: 4)
            .contentShape(RoundedRectangle(cornerRadius: 17))
    }
}

struct ScreenHeader: View {
    let title: String
    var badge: String? = nil
    var dark = false
    let close: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            ToolButton(icon: self.dark ? "xmark" : "chevron.left", key: "action.back",
                       id: self.dark ? "close-stage" : "back", dark: self.dark, action: self.close)
            Text(self.title.localized).font(.system(size: 24, weight: .heavy))
                .lineLimit(1).minimumScaleFactor(0.65)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let badge { Pill(title: badge.localized, active: !self.dark, dark: self.dark) }
        }.foregroundStyle(self.dark ? .white : ink)
    }
}

struct SignPreview: View {
    let work: Work
    var images: SignArtwork.Images = [:]
    var face = true
    var fraction = 1.0
    var tight = false
    var showsBoardEdge = false

    var body: some View {
        Canvas { graphics, size in
            guard self.work.board.usable, size.width > 0, size.height > 0 else { return }
            let paths = Lettering.paths(for: self.work)
            let bounds = self.tight && !paths.bounds.isEmpty
                ? Output.bounds(self.work, paths: paths, images: self.images)
                : CGRect(origin: .zero, size: self.work.board.size)
            let scale = min(size.width / bounds.width, size.height / bounds.height) * self.fraction
            graphics.withCGContext { context in
                context.translateBy(x: size.width / 2, y: size.height / 2)
                context.scaleBy(x: scale, y: -scale)
                context.translateBy(x: -bounds.midX, y: -bounds.midY)
                var art = self.work
                art.inkSaver = false
                SignArtwork.draw(art, in: context, paths: paths, images: self.images, face: self.face)
                if self.showsBoardEdge && art.board.shape != .letters {
                    let edge = Swatch.luminance(art.board.background) < 0.3 ? Swatch.white : Swatch.ink
                    context.setStrokeColor(Swatch.color(edge, alpha: 0.55))
                    context.setLineWidth(1 / scale)
                    context.addPath(SignArtwork.boardPath(art.board, inset: 0.5 / scale))
                    context.strokePath()
                }
            }
        }
        .accessibilityLabel(self.work.text)
    }
}

enum ProofState: String, CaseIterable {
    case empty, draft, ready, overflow, paper, done, photos, size
    var icon: String {
        switch self {
        case .empty: "doc.badge.plus"
        case .draft: "pencil"
        case .ready, .done: "checkmark"
        case .overflow: "text.line.last.and.arrowtriangle.forward"
        case .paper: "doc.on.doc"
        case .photos: "lock"
        case .size: "ruler"
        }
    }
    var tint: Color {
        switch self {
        case .paper, .size, .overflow: gold
        case .draft, .done: cyan
        default: rose
        }
    }
}

struct StateCard: View {
    let state: ProofState
    let id: String
    var title: String? = nil
    let actionKey: String
    let action: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .top, spacing: 9) {
                MarkerIcon(name: self.state.icon, color: self.state.tint)
                VStack(alignment: .leading, spacing: 4) {
                    Text(self.title ?? ("state." + self.state.rawValue).localized).font(.subheadline.weight(.heavy))
                    Text(("detail." + self.state.rawValue).localized).font(.caption).foregroundStyle(.secondary)
                }
            }
            PillButton(title: self.actionKey.localized, id: self.id, selected: true, action: self.action)
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(9)
        .background(self.state.tint.opacity(self.state == .size ? 0 : 0.15), in: RoundedRectangle(cornerRadius: 16))
        .overlay {
            RoundedRectangle(cornerRadius: 16)
                .strokeBorder(self.state.tint.opacity(0.5), style: StrokeStyle(lineWidth: 1, dash: self.state == .size ? [5, 4] : []))
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("state-" + self.state.rawValue)
    }
}

struct NumericRow: View {
    let key: String
    let id: String
    @Binding var value: Double
    let bounds: ClosedRange<Double>
    var step = 1.0

    var body: some View {
        HStack {
            Text(self.key.localized)
            Spacer()
            TextField(self.key.localized, value: self.$value, format: .number.precision(.fractionLength(0...2)))
                .keyboardType(.numbersAndPunctuation).multilineTextAlignment(.trailing)
                .frame(width: 72).frame(minHeight: 44)
                .accessibilityIdentifier(self.id + "-value")
                .onSubmit { self.normalize() }
                .onChange(of: self.value) { _, _ in self.normalize() }
            ToolButton(icon: "minus", key: "action.minus", id: self.id + "-minus") { self.value = max(self.bounds.lowerBound, self.value - self.step) }
            ToolButton(icon: "plus", key: "action.plus", id: self.id + "-plus") { self.value = min(self.bounds.upperBound, self.value + self.step) }
        }
        .font(.subheadline)
    }

    private func normalize() {
        let limit = self.value.isFinite ? min(max(self.value, self.bounds.lowerBound), self.bounds.upperBound) : self.bounds.lowerBound
        if limit != self.value { self.value = limit }
    }
}
