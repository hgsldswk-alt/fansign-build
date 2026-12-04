import CoreText
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

struct EditorView: View {
    @EnvironmentObject private var workspace: Workspace
    @Binding var work: Work
    let close: () -> Void
    let adjust: () -> Void
    let printNow: () -> Void
    let library: () -> Void
    let undo: () -> Void
    let redo: () -> Void
    @State private var layerDetails = false
    @State private var showingFit = false
    @State private var gestureBase: Double?
    @State private var rotationBase: Double?

    var body: some View {
        VStack(spacing: 6) {
            ScreenHeader(title: "editor.title", badge: "status.saved", close: self.close).padding(.horizontal, 14)
            ScrollView {
                VStack(spacing: 8) {
                    self.art
                    Button(action: self.adjust) {
                        CardRow(title: self.work.unfinished ? "editor.text".localized : self.work.text,
                                detail: self.work.style.layout.key.localized, icon: "textformat",
                                pill: "editor.text".localized)
                    }.buttonStyle(.plain).accessibilityIdentifier("editor-text")
                    if self.work.board.usable && !self.work.unfinished && !self.work.style.hidden {
                        SignAction(key: "editor.fit", id: "editor-fit", icon: "arrow.up.left.and.arrow.down.right", tone: .soft) {
                            self.showingFit = true
                        }.accessibilityValue(LayoutFitSheet.sizeLabel(self.work.style.heightMM))
                    }
                    self.styles
                    self.outlines
                    self.palette
                    self.state
                    HStack {
                        ToolButton(icon: "arrow.uturn.backward", key: "editor.undo", id: "undo", action: self.undo)
                        ToolButton(icon: "arrow.uturn.forward", key: "editor.redo", id: "redo", action: self.redo)
                        SignAction(key: "editor.adjust", id: "editor-adjust", icon: "slider.horizontal.3", tone: .soft, action: self.adjust)
                    }
                }.padding(.horizontal, 14).padding(.bottom, 6)
            }.accessibilityIdentifier("editor-scroll")
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("editor-screen")
        .sheet(isPresented: self.$showingFit) {
            let source = self.work
            LayoutFitSheet(work: source, images: self.workspace.artwork(source)) { choice in
                self.work = choice.applying(to: self.work)
            }
        }
    }

    private var art: some View {
        ZStack(alignment: .bottomTrailing) {
            RoundedRectangle(cornerRadius: 18).fill(stagePink)
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(berry.opacity(0.38), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                .padding(.horizontal, 38).padding(.vertical, 13)
            if self.work.board.shape == .fan && self.work.board.background == Swatch.ink {
                ZStack {
                    Image("UchiwaHero").resizable().scaledToFit().accessibilityHidden(true)
                    SignPreview(work: self.work, images: self.workspace.artwork(self.work), face: false)
                        .frame(width: 151, height: 154).offset(y: -22)
                }.frame(maxWidth: .infinity, maxHeight: .infinity).padding(4)
            } else {
                SignPreview(work: self.work, images: self.workspace.artwork(self.work), fraction: 0.96)
                    .padding(5)
            }
            Pill(title: "\(self.work.board.width.formatted()) × \(self.work.board.height.formatted()) mm")
                .padding(6)
        }
        .frame(height: 218).clipped()
        .accessibilityIdentifier("editor-art")
        .gesture(MagnifyGesture().onChanged { value in
            if self.gestureBase == nil { self.gestureBase = self.work.style.heightMM }
            self.work.style.heightMM = min(350, max(3, (self.gestureBase ?? 65) * value.magnification))
        }.onEnded { _ in self.gestureBase = nil })
        .simultaneousGesture(RotateGesture().onChanged { value in
            if self.rotationBase == nil { self.rotationBase = self.work.style.rotation }
            self.work.style.rotation = min(360, max(-360, (self.rotationBase ?? 0) + value.rotation.degrees))
        }.onEnded { _ in self.rotationBase = nil })
    }

    private var styles: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text("editor.style".localized).font(.headline)
                Spacer()
                Text("editor.taste".localized).font(.caption2).foregroundStyle(.secondary)
            }
            HStack(spacing: 5) {
                ForEach([Effect.outline, .puff, .neon, .sparkle], id: \.self) { effect in
                    Button { self.work.style.effect = effect } label: {
                        VStack(spacing: 2) {
                            Image(systemName: self.styleIcon(effect)).font(.system(size: 17, weight: .bold))
                            Text(effect.key.localized).font(.caption2.weight(.heavy)).lineLimit(1).minimumScaleFactor(0.55)
                        }
                        .foregroundStyle(effect == self.work.style.effect ? berry : ink)
                        .frame(maxWidth: .infinity, minHeight: 47)
                        .background(effect == self.work.style.effect ? blush : Color(cgColor: Swatch.color(0xF7F1F3)),
                                    in: RoundedRectangle(cornerRadius: 10))
                        .contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityIdentifier("effect-" + effect.rawValue)
                }
            }
        }.padding(9).signCard()
    }

    private var outlines: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("editor.layers".localized).font(.headline)
                Spacer()
                PillButton(title: self.work.style.outlines.count.formatted() + " " + "editor.layersUnit".localized,
                           id: "outline-details", selected: true) { self.layerDetails.toggle() }
            }
            HStack(spacing: 2) {
                ForEach([0, 1, 2, 3, 4, 6, 8], id: \.self) { count in
                    Button { self.setOutlines(count) } label: {
                        VStack(spacing: 2) {
                            Capsule().fill(count <= self.work.style.outlines.count ? rose : blush).frame(height: 5)
                            Text(count.formatted()).font(.caption.weight(.bold))
                        }.frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityIdentifier("outline-" + String(count))
                }
            }
            if self.layerDetails {
                self.layerControls
            }
        }.padding(9).signCard()
    }

    private var layerControls: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                PillButton(title: "outline.single".localized, id: "outline-single", selected: self.work.style.outlines.count == 1) { self.setOutlines(1) }
                PillButton(title: "outline.double".localized, id: "outline-double", selected: self.work.style.outlines.count == 2) { self.setOutlines(2) }
            }
            Toggle("outline.separate".localized, isOn: self.$work.style.separate)
                .accessibilityIdentifier("outline-separate")
            ForEach(Array(self.work.style.outlines.indices), id: \.self) { index in
                let mm = Binding(get: {
                    self.work.style.outlines.indices.contains(index) ? self.work.style.outlines[index].mm : 1
                }, set: { value in
                    guard self.work.style.outlines.indices.contains(index) else { return }
                    self.work.style.outlines[index].mm = value
                })
                NumericRow(key: "editor.mm", id: "layer-width-\(index)", value: mm, bounds: 0.1...30, step: 0.5)
                ScrollView(.horizontal) {
                    HStack {
                        ForEach(Swatch.standard, id: \.self) { hex in
                            self.swatch(hex, selected: self.work.style.outlines[index].color == hex, id: "layer-\(index)-\(hex)") {
                                self.work.style.outlines[index].color = hex
                            }
                        }
                        ToolButton(icon: "arrow.up", key: "action.up", id: "layer-up-\(index)") { self.swap(index, index - 1) }
                        ToolButton(icon: "arrow.down", key: "action.down", id: "layer-down-\(index)") { self.swap(index, index + 1) }
                        ToolButton(icon: "trash", key: "action.remove", id: "layer-delete-\(index)") {
                            self.work.style.outlines.remove(at: index)
                        }
                    }
                }
            }
            SignAction(key: "outline.add", id: "outline-add", icon: "plus", tone: .soft) {
                self.setOutlines(self.work.style.outlines.count + 1)
            }
        }
    }

    private var palette: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text("editor.colors".localized).font(.headline)
                Spacer()
                PillButton(title: "home.library".localized, id: "editor-library", action: self.library)
            }
            HStack(spacing: 1) {
                ForEach(Array(Swatch.standard.prefix(5)), id: \.self) { color in
                    self.swatch(color, selected: self.work.style.fill == color, id: "fill-\(color)") { self.work.style.fill = color }
                }
            }
            HStack(spacing: 1) {
                PillButton(title: "font.bold".localized, id: "font-bold", selected: self.work.style.font == "HiraginoSans-W8") {
                    self.work.style.font = "HiraginoSans-W8"
                }
                PillButton(title: "font.round".localized, id: "font-round", selected: self.work.style.font == "HiraginoMaruGothicProN-W4") {
                    self.work.style.font = "HiraginoMaruGothicProN-W4"
                }
                PillButton(title: "font.hand".localized, id: "font-hand", selected: self.work.style.font == "ChalkboardSE-Bold") {
                    self.work.style.font = "ChalkboardSE-Bold"
                }
            }
        }.padding(9).signCard()
    }

    @ViewBuilder private var state: some View {
        let bounds = Lettering.paths(for: self.work).bounds
        let available = CGRect(origin: .zero, size: self.work.board.size).insetBy(dx: 6, dy: 7)
        if !self.work.board.usable {
            StateCard(state: .size, id: "enter-size", actionKey: "print.custom", action: self.adjust)
        } else if self.work.unfinished {
            StateCard(state: .draft, id: "fill-draft", actionKey: "editor.text", action: self.adjust)
        } else if !available.contains(bounds) {
            StateCard(state: .overflow, id: "fix-overflow", actionKey: self.work.style.layout == .two ? "editor.reduce" : "layout.two") {
                if self.work.style.layout == .two { self.work.style.heightMM = max(3, self.work.style.heightMM * 0.75) }
                else { self.work.style.layout = .two }
            }
        } else {
            StateCard(state: .ready, id: "ready-print", actionKey: "print.title", action: self.printNow)
        }
    }

    private func styleIcon(_ effect: Effect) -> String {
        switch effect {
        case .outline: "square.on.square"
        case .puff: "textformat.size.larger"
        case .neon: "bolt"
        default: "sparkle"
        }
    }

    private func setOutlines(_ count: Int) {
        guard count >= 0 else { return }
        var next = self.work.style.outlines
        let added = max(0, count - next.count)
        let used = next.reduce(0) { $0 + $1.mm }
        if added > 0 && used + Double(added) * 2 >= min(self.work.board.width, self.work.board.height) / 2 {
            self.workspace.notice = SignError.tooLarge.localizedDescription
            return
        }
        while next.count < count { next.append(Outline(color: Swatch.standard[next.count % Swatch.standard.count], mm: 2)) }
        self.work.style.outlines = Array(next.prefix(count))
    }

    private func swap(_ a: Int, _ b: Int) {
        guard self.work.style.outlines.indices.contains(b) else { return }
        self.work.style.outlines.swapAt(a, b)
    }

    private func swatch(_ color: UInt32, selected: Bool, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Circle().fill(Color(cgColor: Swatch.color(color))).frame(width: 25, height: 25)
                .overlay { Circle().strokeBorder(ink.opacity(0.22)) }
                .padding(3).overlay { if selected { Circle().strokeBorder(ink, lineWidth: 2) } }
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(String(format: "#%06X", color)).accessibilityIdentifier(id)
            .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct LayoutFitSheet: View {
    let work: Work
    let images: SignArtwork.Images
    let apply: (LayoutFit) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var choices: [LayoutFit]?
    @State private var selection: TextLayout?

    private var selected: LayoutFit? { self.choices?.first { $0.layout == self.selection } }

    static func sizeLabel(_ height: Double) -> String {
        String(format: "editor.fitSize".localized, locale: .current, height)
    }

    var body: some View {
        VStack(spacing: 8) {
            ScreenHeader(title: "editor.fit", close: { self.dismiss() })
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text("editor.fitGuide".localized).font(.subheadline).foregroundStyle(ink)
                    SignPreview(work: self.selected?.applying(to: self.work) ?? self.work,
                                images: self.images, fraction: 0.92)
                        .frame(height: 282).frame(maxWidth: .infinity)
                        .background(stagePink, in: RoundedRectangle(cornerRadius: 18)).clipped()
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(self.work.text)
                        .accessibilityIdentifier("fit-preview")

                    if let choices = self.choices {
                        if choices.isEmpty {
                            Text("editor.fitUnavailable".localized).font(.subheadline).foregroundStyle(.secondary)
                                .accessibilityIdentifier("fit-unavailable")
                        } else {
                            HStack(alignment: .top, spacing: 7) {
                                ForEach(choices) { self.option($0) }
                            }
                        }
                    } else {
                        ProgressView("editor.fitCalculating".localized).frame(maxWidth: .infinity)
                    }
                }.padding(.bottom, 6)
            }.accessibilityIdentifier("fit-scroll")

            if let selected = self.selected {
                SignAction(key: "editor.fitApply", id: "fit-apply", icon: "checkmark") {
                    self.apply(selected)
                    self.dismiss()
                }
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 12).background(warm.ignoresSafeArea())
        .accessibilityElement(children: .contain).accessibilityIdentifier("fit-screen")
        .task {
            let source = self.work
            let calculation = Task.detached(priority: .userInitiated) { LayoutFit.choices(for: source) }
            let results = await withTaskCancellationHandler(operation: { await calculation.value },
                                                            onCancel: { calculation.cancel() })
            guard !Task.isCancelled else { return }
            self.choices = results
            self.selection = results.max { $0.heightMM < $1.heightMM }?.layout
        }
    }

    private func option(_ choice: LayoutFit) -> some View {
        let selected = self.selection == choice.layout
        let title = (choice.layout == .two ? "editor.fitTwo" : choice.layout.key).localized
        return Button { self.selection = choice.layout } label: {
            VStack(spacing: 4) {
                SignPreview(work: choice.applying(to: self.work), images: self.images, fraction: 0.9)
                    .frame(height: 86).accessibilityHidden(true)
                Text(title).font(.caption.weight(.heavy))
                    .lineLimit(2).minimumScaleFactor(0.8)
                Text(Self.sizeLabel(choice.heightMM)).font(.caption.monospacedDigit())
                    .lineLimit(1).minimumScaleFactor(0.8)
            }.foregroundStyle(selected ? berry : ink)
                .frame(maxWidth: .infinity).padding(6)
                .background(selected ? blush : .white, in: RoundedRectangle(cornerRadius: 13))
                .overlay { RoundedRectangle(cornerRadius: 13).strokeBorder(selected ? berry : ink.opacity(0.14)) }
                .contentShape(Rectangle())
        }.buttonStyle(.plain)
            .accessibilityLabel(title)
            .accessibilityValue(Self.sizeLabel(choice.heightMM))
            .accessibilityAddTraits(selected ? .isSelected : [])
            .accessibilityIdentifier("fit-option-" + choice.layout.rawValue)
    }
}

struct AdjustView: View {
    @EnvironmentObject private var workspace: Workspace
    @Binding var work: Work
    let close: () -> Void
    var individualImageSave = true
    var allowsCustomColors = false
    @State private var photo: PhotosPickerItem?
    @State private var fileKind = ImportKind.image
    @State private var showFiles = false
    @State private var backgroundRemoval = true
    @State private var selectedGlyph = 0
    @State private var imageBusy = false
    @State private var pendingImage: Data?
    @State private var pendingSticker = Sticker(x: 0.72, y: 0.30, sizeMM: 52, edgeMM: 1.5)
    @State private var drawing = false
    @State private var strokes: [[CGPoint]] = []
    @State private var fontSearch = ""
    @State private var showFonts = false

    private enum ImportKind { case image, font }

    var body: some View {
        VStack(spacing: 7) {
            ScreenHeader(title: "editor.adjust", close: self.close).padding(.horizontal, 14)
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    self.textFields
                    self.layoutFields
                    self.styleFields
                    self.boardFields
                    self.stickerFields
                }.padding(.horizontal, 14).padding(.bottom, 12)
            }.accessibilityIdentifier("adjust-scroll")
        }
        .fileImporter(isPresented: self.$showFiles, allowedContentTypes: self.fileKind == .image ? [.image] : [.trueTypeFont, .openTypeFont]) { result in
            do {
                let file = try result.get()
                if self.fileKind == .font { self.work.style.font = try self.workspace.installFont(file) }
                else { self.loadImage(try PlatformFiles.read(file, limit: SafeImage.maxBytes)) }
            } catch { self.workspace.notice = error.localizedDescription }
        }
        .onChange(of: self.photo) { _, item in
            guard let item else { return }
            Task {
                defer { self.photo = nil }
                do {
                    if let data = try await item.loadTransferable(type: Data.self) { self.loadImage(data) }
                } catch { self.workspace.notice = error.localizedDescription }
            }
        }
    }

    private var textFields: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("editor.text".localized).font(.headline)
            CursorEditor(text: self.$work.text, cursor: self.$work.cursor).frame(height: 100)
                .accessibilityIdentifier("work-text")
            TextField("editor.name".localized, text: self.$work.title)
                .textFieldStyle(.roundedBorder).accessibilityIdentifier("work-title")
                .onChange(of: self.work.title) { _, text in
                    if text.count > 80 { self.work.title = String(text.prefix(80)) }
                }
            TextField("editor.event".localized, text: self.$work.event)
                .textFieldStyle(.roundedBorder).accessibilityIdentifier("work-event")
            Toggle("works.favorite".localized, isOn: self.$work.favorite).accessibilityIdentifier("work-favorite")
        }.padding(10).signCard()
    }

    private var layoutFields: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("editor.layout".localized).font(.headline)
            Picker("editor.layout".localized, selection: self.$work.style.layout) {
                ForEach(TextLayout.allCases, id: \.self) { Text($0.key.localized).tag($0) }
            }.accessibilityIdentifier("layout-picker")
            NumericRow(key: "editor.height", id: "glyph-height", value: self.$work.style.heightMM, bounds: 3...350, step: 2)
            NumericRow(key: "editor.spacing", id: "glyph-spacing", value: self.$work.style.spacingMM, bounds: -20...30)
            NumericRow(key: "editor.rotation", id: "glyph-rotation", value: self.$work.style.rotation, bounds: -360...360, step: 5)
            NumericRow(key: "editor.offsetX", id: "glyph-x", value: self.$work.style.xMM, bounds: -1200...1200, step: 2)
            NumericRow(key: "editor.offsetY", id: "glyph-y", value: self.$work.style.yMM, bounds: -1200...1200, step: 2)
            Toggle("editor.hideText".localized, isOn: self.$work.style.hidden).accessibilityIdentifier("hide-text")
            self.glyphFields
        }.padding(10).signCard()
    }

    @ViewBuilder private var glyphFields: some View {
        let characters = Array(self.work.text.filter { !$0.isNewline })
        if !characters.isEmpty {
            let current = min(self.selectedGlyph, characters.count - 1)
            Picker("editor.glyph".localized, selection: self.$selectedGlyph) {
                ForEach(characters.indices, id: \.self) { i in Text("\(i + 1) · \(characters[i])").tag(i) }
            }.accessibilityIdentifier("glyph-picker")
            NumericRow(key: "editor.offsetX", id: "single-glyph-x", value: self.glyph(current, \.xMM), bounds: -300...300)
            NumericRow(key: "editor.offsetY", id: "single-glyph-y", value: self.glyph(current, \.yMM), bounds: -300...300)
            NumericRow(key: "editor.rotation", id: "single-glyph-angle", value: self.glyph(current, \.rotation), bounds: -360...360)
            NumericRow(key: "editor.scale", id: "single-glyph-scale", value: self.glyph(current, \.scale), bounds: 0.2...3, step: 0.1)
        }
    }

    private func glyph(_ index: Int, _ property: WritableKeyPath<GlyphAdjustment, Double>) -> Binding<Double> {
        Binding {
            (self.work.style.glyphs.first { $0.index == index } ?? GlyphAdjustment(index: index))[keyPath: property]
        } set: { value in
            var values = self.work.style.glyphs
            var edit = values.first { $0.index == index } ?? GlyphAdjustment(index: index)
            edit[keyPath: property] = value
            values.removeAll { $0.index == index }
            if edit != GlyphAdjustment(index: index) { values.append(edit) }
            self.work.style.glyphs = values.sorted { $0.index < $1.index }
        }
    }

    private var styleFields: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("editor.style".localized).font(.headline)
            Picker("editor.style".localized, selection: self.$work.style.effect) {
                ForEach(Effect.allCases, id: \.self) { Text($0.key.localized).tag($0) }
            }.accessibilityIdentifier("effect-picker")
            self.colorPicker("editor.colors", id: "fill-picker", value: self.$work.style.fill)
            Toggle("effect.gradient".localized, isOn: self.$work.style.gradient).accessibilityIdentifier("gradient-toggle")
            if self.work.style.gradient || self.work.style.effect == .gradient {
                self.colorPicker("editor.second", id: "gradient-second", value: self.$work.style.second)
                NumericRow(key: "editor.rotation", id: "gradient-angle", value: self.$work.style.gradientAngle, bounds: -360...360, step: 15)
            }
            NumericRow(key: "editor.weight", id: "glyph-weight", value: self.$work.style.boldMM, bounds: 0...8, step: 0.25)
            Button { self.showFonts.toggle() } label: {
                CardRow(title: "editor.font".localized, detail: self.work.style.font, icon: "textformat")
            }.buttonStyle(.plain).accessibilityIdentifier("font-catalog")
            if self.showFonts { self.fonts }
            SignAction(key: "editor.importFont", id: "font-file", icon: "doc", tone: .soft) {
                self.fileKind = .font; self.showFiles = true
            }
        }.padding(10).signCard()
    }

    private var fonts: some View {
        let chosen = Set(self.workspace.archive.fonts)
        let families = UIFont.familyNames.sorted()
        let names = families.compactMap { family -> String? in
            let available = UIFont.fontNames(forFamilyName: family)
            return available.first(where: { $0.hasSuffix("-Bold") }) ?? available.first
        }.filter { !chosen.contains($0) }
        let items = (self.workspace.archive.fonts + names).filter {
            self.fontSearch.isEmpty || $0.localizedCaseInsensitiveContains(self.fontSearch)
        }
        return VStack {
            TextField("action.search".localized, text: self.$fontSearch)
                .textFieldStyle(.roundedBorder).accessibilityIdentifier("font-search")
            Text(String(format: "editor.fallback".localized, Lettering.fallbackCount(self.work.text, font: self.work.style.font)))
                .font(.caption).accessibilityIdentifier("font-fallback")
            ScrollView(.horizontal) {
                LazyHStack {
                    ForEach(items, id: \.self) { name in
                        PillButton(title: name, id: "font-" + name, selected: name == self.work.style.font) { self.work.style.font = name }
                    }
                }
            }
        }
    }

    private var boardFields: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("print.custom".localized).font(.headline)
            ScrollView(.horizontal) {
                HStack {
                    ForEach(Array(Board.presets.enumerated()), id: \.offset) { index, preset in
                        PillButton(title: "\(Int(preset.1)) × \(Int(preset.2))", id: "board-preset-\(index)",
                                   selected: self.work.board.width == preset.1 && self.work.board.height == preset.2) {
                            var copy = self.work
                            copy.board.shape = preset.0; copy.board.width = preset.1; copy.board.height = preset.2
                            self.work = copy
                        }
                    }
                }
            }
            Picker("editor.shape".localized, selection: self.$work.board.shape) {
                ForEach(BoardShape.allCases, id: \.self) { Text(("shape." + $0.rawValue).localized).tag($0) }
            }.accessibilityIdentifier("board-shape")
            NumericRow(key: "editor.width", id: "board-width", value: self.$work.board.width, bounds: 15...1200)
            NumericRow(key: "editor.height", id: "board-height", value: self.$work.board.height, bounds: 15...1200)
            self.colorPicker("editor.background", id: "board-background", value: self.$work.board.background)
        }.padding(10).signCard()
    }

    private var stickerFields: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("library.sticker".localized).font(.headline)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 3), count: 6), spacing: 3) {
                ForEach(Sticker.symbols, id: \.self) { symbol in
                    ToolButton(icon: symbol, key: "library.sticker", id: "sticker-" + symbol) {
                        if self.work.stickers.count < 24 { self.work.stickers.append(Sticker(symbol: symbol)) }
                    }
                }
            }
            Toggle("editor.cutout".localized, isOn: self.$backgroundRemoval).accessibilityIdentifier("remove-background")
            if self.workspace.archive.pro || !self.workspace.archive.tastes.spent.contains(.image) {
                PhotosPicker(selection: self.$photo, matching: .images, photoLibrary: .shared()) {
                    CardRow(title: "editor.photo".localized, icon: "photo", color: cyan)
                }.buttonStyle(.plain).accessibilityIdentifier("photo-import").disabled(self.imageBusy)
            } else {
                SignAction(key: "editor.photo", id: "photo-import", tone: .soft) { self.workspace.gate(.image) }
            }
            SignAction(key: "editor.file", id: "image-file", icon: "folder", tone: .soft) {
                if self.workspace.canStart(.image) { self.fileKind = .image; self.showFiles = true }
            }.disabled(self.imageBusy)
            if self.workspace.archive.pro || !self.workspace.archive.tastes.spent.contains(.image) {
                SignAction(key: "editor.draw", id: "sticker-draw", icon: "pencil.tip", tone: .soft) {
                    self.strokes = []; self.drawing.toggle()
                }
            }
            if self.drawing { self.drawingPanel }
            if self.pendingImage != nil { self.imagePreview }
            if self.imageBusy { ProgressView().accessibilityIdentifier("image-processing") }
            ForEach(Array(self.work.stickers.indices), id: \.self) { index in
                self.stickerControls(index)
            }
        }.padding(10).signCard()
    }

    private func stickerControls(_ index: Int) -> some View {
        DisclosureGroup("library.sticker".localized + " " + (index + 1).formatted()) {
            Toggle("editor.hideText".localized, isOn: self.$work.stickers[index].hidden).accessibilityIdentifier("sticker-hide-\(index)")
            NumericRow(key: "editor.size", id: "sticker-size-\(index)", value: self.$work.stickers[index].sizeMM, bounds: 1...500)
            NumericRow(key: "editor.offsetX", id: "sticker-x-\(index)", value: self.$work.stickers[index].x, bounds: -1...2, step: 0.05)
            NumericRow(key: "editor.offsetY", id: "sticker-y-\(index)", value: self.$work.stickers[index].y, bounds: -1...2, step: 0.05)
            NumericRow(key: "editor.rotation", id: "sticker-rotation-\(index)", value: self.$work.stickers[index].rotation, bounds: -360...360, step: 5)
            if self.work.stickers[index].image != nil {
                NumericRow(key: "editor.crop", id: "sticker-crop-\(index)", value: self.$work.stickers[index].crop, bounds: 0...0.44, step: 0.02)
                NumericRow(key: "editor.edge", id: "sticker-edge-\(index)", value: self.$work.stickers[index].edgeMM, bounds: 0...10, step: 0.5)
            }
            self.colorPicker("editor.colors", id: "sticker-color-\(index)", value: self.$work.stickers[index].color)
            SignAction(key: "action.remove", id: "sticker-remove-\(index)", icon: "trash", tone: .soft) {
                self.work.stickers.remove(at: index)
            }
        }.accessibilityIdentifier("sticker-detail-\(index)")
    }

    @ViewBuilder private func colorPicker(_ key: String, id: String, value: Binding<UInt32>) -> some View {
        if self.allowsCustomColors {
            ColorPicker(key.localized, selection: Binding<Color>(get: {
                Color(cgColor: Swatch.color(value.wrappedValue))
            }, set: { selected in
                var red = CGFloat.zero, green = CGFloat.zero, blue = CGFloat.zero, alpha = CGFloat.zero
                guard UIColor(selected).getRed(&red, green: &green, blue: &blue, alpha: &alpha) else { return }
                let channels = [red, green, blue].map { UInt32((min(1, max(0, $0)) * 255).rounded()) }
                value.wrappedValue = (channels[0] << 16) | (channels[1] << 8) | channels[2]
            }), supportsOpacity: false)
            .accessibilityIdentifier(id)
        } else {
            Picker(key.localized, selection: value) {
                ForEach(Array(Set(Swatch.standard + [value.wrappedValue])).sorted(), id: \.self) { color in
                    Label(String(format: "#%06X", color), systemImage: "circle.fill")
                        .foregroundStyle(Color(cgColor: Swatch.color(color))).tag(color)
                }
            }.accessibilityIdentifier(id)
        }
    }

    private var drawingPanel: some View {
        VStack(spacing: 5) {
            Canvas { graphics, size in
                for points in self.strokes {
                    guard let first = points.first else { continue }
                    var line = Path()
                    line.move(to: CGPoint(x: first.x * size.width, y: first.y * size.height))
                    for point in points.dropFirst() { line.addLine(to: CGPoint(x: point.x * size.width, y: point.y * size.height)) }
                    graphics.stroke(line, with: .color(rose), style: StrokeStyle(lineWidth: 7, lineCap: .round, lineJoin: .round))
                }
            }
            .frame(height: 160)
            .background(stagePink, in: RoundedRectangle(cornerRadius: 11))
            .overlay {
                GeometryReader { geometry in
                    Rectangle().fill(.clear).contentShape(Rectangle()).gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { value in
                                let position = CGPoint(
                                    x: min(1, max(0, value.location.x / max(1, geometry.size.width))),
                                    y: min(1, max(0, value.location.y / max(1, geometry.size.height)))
                                )
                                if value.translation == .zero || self.strokes.isEmpty { self.strokes.append([position]) }
                                else if self.strokes[self.strokes.count - 1].count < 500 {
                                    self.strokes[self.strokes.count - 1].append(position)
                                }
                            }
                    )
                }
            }
            .accessibilityLabel("editor.draw".localized).accessibilityIdentifier("draw-area")
            HStack {
                SignAction(key: "editor.undo", id: "draw-undo", tone: .soft) { _ = self.strokes.popLast() }
                SignAction(key: "action.use", id: "draw-use") { self.queueDrawing() }
            }
        }
    }

    private var imagePreview: some View {
        VStack(spacing: 5) {
            if let pending = self.pendingImage, let image = SafeImage.decode(pending) {
                Image(decorative: image, scale: 1).resizable().scaledToFit().frame(height: 116)
                    .background(stagePink).accessibilityIdentifier("image-import-preview")
            }
            NumericRow(key: "editor.crop", id: "pending-crop", value: self.$pendingSticker.crop, bounds: 0...0.44, step: 0.02)
            NumericRow(key: "editor.edge", id: "pending-edge", value: self.$pendingSticker.edgeMM, bounds: 0...10, step: 0.5)
            self.colorPicker("editor.colors", id: "pending-image-color", value: self.$pendingSticker.color)
            HStack {
                SignAction(key: "action.close", id: "image-discard", tone: .soft) { self.pendingImage = nil }
                SignAction(key: "action.save", id: "image-commit") {
                    guard let bytes = self.pendingImage else { return }
                    do {
                        self.work = try self.workspace.attachImage(bytes, to: self.work, sticker: self.pendingSticker,
                                                                   save: self.individualImageSave)
                        self.pendingImage = nil
                    } catch { self.workspace.notice = error.localizedDescription }
                }
            }
        }
    }

    private func queueDrawing() {
        guard self.strokes.contains(where: { $0.count > 1 }), self.workspace.canStart(.image) else { return }
        do {
            let image = try Output.bitmap(size: CGSize(width: 720, height: 360), scale: 1) { c in
                c.setStrokeColor(Swatch.color(Swatch.rose))
                c.setLineCap(.round); c.setLineJoin(.round); c.setLineWidth(16)
                for points in self.strokes {
                    guard let first = points.first else { continue }
                    c.move(to: CGPoint(x: first.x * 720, y: (1 - first.y) * 360))
                    for p in points.dropFirst() { c.addLine(to: CGPoint(x: p.x * 720, y: (1 - p.y) * 360)) }
                }
                c.strokePath()
            }
            self.pendingImage = try Output.encode(image, type: .png)
            self.drawing = false
        } catch { self.workspace.notice = error.localizedDescription }
    }

    private func loadImage(_ data: Data) {
        guard !self.imageBusy, self.workspace.canStart(.image) else { return }
        self.imageBusy = true
        let remove = self.backgroundRemoval
        Task {
            defer { self.imageBusy = false }
            do {
                let result = try await Task.detached { try SafeImage.normalized(data, removeBackground: remove) }.value
                self.pendingImage = result
            } catch { self.workspace.notice = error.localizedDescription }
        }
    }
}

struct CursorEditor: UIViewRepresentable {
    @Binding var text: String
    @Binding var cursor: Int?

    func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        view.delegate = context.coordinator
        view.font = .preferredFont(forTextStyle: .body)
        view.text = self.text
        view.accessibilityIdentifier = "work-text"
        view.layer.cornerRadius = 9
        view.backgroundColor = UIColor(cgColor: Swatch.color(Swatch.cream))
        view.selectedRange = NSRange(location: min(self.cursor ?? self.text.utf16.count, self.text.utf16.count), length: 0)
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        context.coordinator.parent = self
        if view.text != self.text { view.text = self.text }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: CursorEditor
        init(_ parent: CursorEditor) { self.parent = parent }

        func textViewDidChange(_ textView: UITextView) {
            guard textView.markedTextRange == nil else { return }
            let value = String(textView.text.prefix(144))
            if value != textView.text { textView.text = value }
            self.parent.text = value
        }

        func textViewDidChangeSelection(_ textView: UITextView) {
            guard textView.isFirstResponder, textView.markedTextRange == nil else { return }
            self.parent.cursor = textView.selectedRange.location
        }
    }
}
