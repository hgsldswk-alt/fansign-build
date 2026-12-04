import AVFoundation
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

struct DistanceView: View {
    @EnvironmentObject private var workspace: Workspace
    let work: Work
    let close: () -> Void
    let stage: () -> Void
    let shorten: () -> Void
    let twoLines: () -> Void
    @State private var metres = 30
    @State private var light = false
    @State private var phone = false

    var body: some View {
        let paths = Lettering.paths(for: self.work)
        let height = paths.glyphs.map { $0.boundingBoxOfPath.height }.max() ?? 0
        let outer = self.work.style.outlines.last?.color ?? self.work.style.fill
        let background = self.light ? Swatch.cream : self.work.board.background
        let showsPaperFace = !self.phone && self.work.board.shape != .letters
        let textBackground = showsPaperFace ? self.work.board.background : background
        let contrast = Swatch.contrast(outer, textBackground)
        let faceContrast = Swatch.contrast(self.work.style.fill, self.work.style.outlines.first?.color ?? textBackground)
        let phoneHeight = self.work.phoneLayout == .two ? 30.0 : 51.0
        let physicalHeight = self.phone ? phoneHeight : height
        let atThirtyCM = 2 * 300 * tan(atan(physicalHeight / 2 / (Double(self.metres) * 1000)))
        return VStack(spacing: 6) {
            ScreenHeader(title: "stage.distance", dark: true, close: self.close).padding(.horizontal, 14)
            ScrollView {
                VStack(alignment: .leading, spacing: 9) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 21).fill(Color(cgColor: Swatch.color(background)))
                            .overlay { RoundedRectangle(cornerRadius: 21).strokeBorder(.white.opacity(0.23)) }
                        GeometryReader { proxy in
                            let images = self.workspace.artwork(self.work)
                            Group {
                                if self.phone {
                                    let card = resizedForStage(self.work, size: CGSize(width: 310, height: 145))
                                    let visualHeight = max(1, atThirtyCM * max(1, proxy.size.width / 65))
                                    SignPreview(work: card, images: images, face: false, tight: true)
                                        .frame(width: max(3, visualHeight * 3.1), height: visualHeight * 2.1)
                                } else if self.work.board.usable {
                                    let board = self.work.board
                                    let fit = min(proxy.size.width / board.width, proxy.size.height / board.height)
                                    let scale = fit * 0.78 * sqrt(5.0 / Double(self.metres))
                                    SignPreview(work: self.work, images: images, showsBoardEdge: true)
                                        .frame(width: board.width * scale, height: board.height * scale)
                                        .accessibilityElement(children: .ignore)
                                        .accessibilityLabel(self.work.text)
                                        .accessibilityIdentifier("distance-preview")
                                }
                            }.position(x: proxy.size.width / 2, y: proxy.size.height / 2)
                        }
                    }.frame(height: 290)
                    self.distances
                    HStack {
                        PillButton(title: "stage.dark".localized, id: "distance-dark", selected: !self.light, dark: true) { self.light = false }
                        PillButton(title: "stage.bright".localized, id: "distance-bright", selected: self.light, dark: true) { self.light = true }
                        Spacer()
                        PillButton(title: "stage.paper".localized, id: "distance-paper", selected: !self.phone, dark: true) { self.phone = false }
                        PillButton(title: "stage.phone".localized, id: "distance-phone", selected: self.phone, dark: true) { self.phone = true }
                    }
                    Text((self.phone ? "stage.hold" : "stage.paperScale").localized).font(.caption)
                    Text(String(format: "stage.metrics".localized, physicalHeight, contrast, faceContrast))
                        .font(.caption.monospacedDigit()).accessibilityIdentifier("distance-metrics")
                    Text(String(format: "stage.minimum".localized, Double(self.metres) * 4.36, paths.bounds.width))
                        .font(.caption.monospacedDigit())
                    if physicalHeight < Double(self.metres) * 4.36 || contrast < 3 || faceContrast < 3 {
                        HStack {
                            SignAction(key: "layout.two", id: "distance-two", tone: .soft, action: self.twoLines)
                            SignAction(key: "stage.shorten", id: "distance-shorten", tone: .soft, action: self.shorten)
                        }
                    }
                    Text("stage.venue".localized).font(.caption)
                    SignAction(key: "stage.full", id: "distance-stage", icon: "arrow.up.left.and.arrow.down.right", action: self.stage)
                }.padding(.horizontal, 14).padding(.bottom, 10)
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("distance-scroll")
        }.foregroundStyle(.white).background(ink.ignoresSafeArea()).accessibilityElement(children: .contain).accessibilityIdentifier("distance-screen")
    }

    private var distances: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("stage.estimate".localized).font(.subheadline.weight(.heavy))
            HStack(spacing: 0) {
                ForEach([5, 10, 15, 20, 30, 45, 60], id: \.self) { m in
                    PillButton(title: "\(m)m", id: "distance-\(m)", selected: self.metres == m, dark: true) { self.metres = m }
                        .frame(maxWidth: .infinity)
                }
            }
        }.padding(8).background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 13))
    }
}

func resizedForStage(_ source: Work, size: CGSize) -> Work {
    var work = source
    work.board = Board(width: size.width, height: size.height, shape: .letters, background: Swatch.ink)
    work.style.layout = source.phoneLayout
    work.style.heightMM = min(68, max(28, size.height / 2.6))
    work.style.xMM = 0; work.style.yMM = 0
    work.style.rotation = 0
    work.stickers = source.stickers.map {
        var sticker = $0
        sticker.sizeMM *= min(1, size.height / max(source.board.height, 1))
        return sticker
    }
    return work
}

enum StageArtwork {
    static func draw(_ source: Work, size: CGSize, images: SignArtwork.Images, time: Double, in c: CGContext) {
        let work = resizedForStage(source, size: CGSize(width: 320, height: 160))
        let paths = Lettering.paths(for: work)
        let bounds = Output.bounds(work, paths: paths, images: images)
        guard !bounds.isEmpty else { return }
        let mode = work.screenMode
        let factor = mode == .pulse ? 0.94 + sin(time * 1.7) * 0.045 : 1
        let fit = min(size.width * 0.88 / bounds.width, size.height * 0.83 / bounds.height) * factor
        let scrollWidth = bounds.width * fit + size.width
        let scrollShift = mode == .scroll ? scrollWidth / 2 -
            (time * size.width * 0.22 * work.scrollSpeed).truncatingRemainder(dividingBy: scrollWidth) : 0
        c.saveGState()
        c.translateBy(x: size.width / 2, y: size.height / 2)
        if work.mirrored { c.scaleBy(x: -1, y: 1) }
        c.translateBy(x: scrollShift, y: 0)
        c.scaleBy(x: fit, y: fit)
        c.translateBy(x: -bounds.midX, y: -bounds.midY)
        if mode == .cycle { c.setAlpha(0.78 + sin(time * 0.95) * 0.18) }
        SignArtwork.draw(work, in: c, paths: paths, images: images, face: false)
        c.restoreGState()
        if mode == .dots {
            c.setFillColor(Swatch.color(Swatch.ink, alpha: 0.35))
            let step = max(5, size.height / 70)
            for y in stride(from: 0.0, to: Double(size.height), by: step) {
                for x in stride(from: 0.0, to: Double(size.width), by: step) {
                    c.fillEllipse(in: CGRect(x: x, y: y, width: 1.7, height: 1.7))
                }
            }
        }
        if [.confetti, .stars, .hearts].contains(mode) {
            for i in 0..<14 {
                let x = size.width * Double((i * 31 + 11) % 97) / 97
                let y = size.height * ((Double(i * 11 % 43) / 43 + time * 0.09).truncatingRemainder(dividingBy: 1))
                let symbol = mode == .stars ? "✦" : mode == .hearts ? "♥" : "▪"
                Output.label(symbol, at: CGPoint(x: x, y: y), size: 13, in: c, color: i.isMultiple(of: 2) ? Swatch.gold : Swatch.cyan)
            }
        }
    }
}

struct StageView: View {
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.scenePhase) private var phase
    @State var work: Work
    let images: SignArtwork.Images
    let change: (Work) -> Void
    let close: () -> Void
    @State private var controls = true
    @State private var initialBrightness: CGFloat?
    @State private var priorIdle = false
    @State private var bright = true
    @State private var began = Date()
    @State private var active = false

    var body: some View {
        VStack(spacing: 8) {
            if self.controls {
                ScreenHeader(title: "stage.title", badge: "status.saved", dark: true, close: self.close)
            }
            Button { self.controls.toggle() } label: {
                ZStack {
                    RoundedRectangle(cornerRadius: self.controls ? 21 : 0).fill(ink)
                    TimelineView(.animation(minimumInterval: 1.0 / 30,
                                            paused: self.reduced || self.work.screenMode == .still)) { context in
                        Canvas { graphics, size in
                            var frame = self.work
                            if self.reduced { frame.screenMode = .still }
                            graphics.withCGContext { c in
                                c.translateBy(x: 0, y: size.height)
                                c.scaleBy(x: 1, y: -1)
                                StageArtwork.draw(frame, size: size, images: self.images,
                                                  time: max(0, context.date.timeIntervalSince(self.began)), in: c)
                            }
                        }
                    }
                    if self.controls {
                        VStack {
                            HStack { Image(systemName: "sparkle").foregroundStyle(gold); Spacer() }
                            Spacer()
                            HStack { Spacer(); Image(systemName: "sparkle").foregroundStyle(cyan) }
                        }.padding(18).accessibilityHidden(true)
                    }
                }
                .overlay { if self.controls { RoundedRectangle(cornerRadius: 21).strokeBorder(.white.opacity(0.21)) } }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityLabel(self.work.text).accessibilityIdentifier("stage-canvas")
            if self.controls { self.tools }
        }
        .overlay(alignment: .topTrailing) {
            if !self.controls {
                ToolButton(icon: "xmark", key: "action.close", id: "close-stage-minimal", dark: true, action: self.close)
                    .padding(4)
            }
        }
        .padding(self.controls ? 12 : 0)
        .background(ink.ignoresSafeArea())
        .foregroundStyle(.white)
        .persistentSystemOverlays(self.controls ? .automatic : .hidden)
        .statusBarHidden(!self.controls)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("stage-screen")
        .onAppear {
            self.initialBrightness = self.screen?.brightness
            self.priorIdle = UIApplication.shared.isIdleTimerDisabled
            self.start()
        }
        .task {
            guard !Launch.testing else { return }
            try? await Task.sleep(for: .milliseconds(1600))
            if !Task.isCancelled { self.controls = false }
        }
        .onChange(of: self.work) { _, work in self.change(work) }
        .onDisappear {
            self.stop()
            SignAppDelegate.rotate(.portrait)
        }
        .onChange(of: self.phase) { _, phase in
            if phase == .active { self.start() } else { self.stop() }
        }
    }

    private var tools: some View {
        VStack(alignment: .leading, spacing: 2) {
            ScrollView(.horizontal) {
                HStack(spacing: 5) {
                    Picker("stage.mode".localized, selection: self.$work.screenMode) {
                        ForEach(ScreenMode.allCases, id: \.self) { Text(("mode." + $0.rawValue).localized).tag($0) }
                    }
                    .tint(gold).accessibilityIdentifier("stage-mode")
                    Picker("editor.layout".localized, selection: self.$work.phoneLayout) {
                        ForEach(TextLayout.allCases, id: \.self) { Text($0.key.localized).tag($0) }
                    }.tint(gold).accessibilityIdentifier("stage-layout")
                    PillButton(title: "stage.rotate".localized, id: "stage-rotate", dark: true) {
                        self.work.landscapeScreen.toggle()
                        SignAppDelegate.rotate(self.work.landscapeScreen ? .landscapeRight : .portrait)
                    }
                    PillButton(title: "stage.brightness".localized, id: "stage-brightness", selected: self.bright, dark: true) {
                        self.bright.toggle()
                        self.screen?.brightness = self.bright ? 1 : (self.initialBrightness ?? 0.65)
                    }
                    PillButton(title: "stage.mirror".localized, id: "stage-mirror", selected: self.work.mirrored, dark: true) { self.work.mirrored.toggle() }
                    Pill(title: "stage.offline".localized, dark: true)
                }
            }
            if self.work.screenMode == .scroll {
                HStack {
                    Text("stage.speed".localized).font(.caption2)
                    Slider(value: self.$work.scrollSpeed, in: 0.25...4, step: 0.25)
                        .accessibilityIdentifier("stage-speed")
                }
            }
            Text("stage.venue".localized).font(.caption2).foregroundStyle(.white.opacity(0.8))
        }
    }

    private var screen: UIScreen? {
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .first(where: { $0.activationState == .foregroundActive })?.screen ?? UIScreen.main
    }

    private func start() {
        guard !self.active else { return }
        self.active = true
        SignAppDelegate.rotate(self.work.landscapeScreen ? .landscapeRight : .portrait)
        UIApplication.shared.isIdleTimerDisabled = true
        if self.bright { self.screen?.brightness = 1 }
    }

    private func stop() {
        guard self.active else { return }
        self.active = false
        UIApplication.shared.isIdleTimerDisabled = self.priorIdle
        if let old = self.initialBrightness { self.screen?.brightness = old }
    }
}

enum StageExport {
    static let frames = 48
    static let fps: Int32 = 12
    static let size = CGSize(width: 768, height: 432)

    static func frame(_ work: Work, images: SignArtwork.Images, time: Double) throws -> CGImage {
        try Output.bitmap(size: Self.size, scale: 1) { c in
            c.setFillColor(Swatch.color(Swatch.ink))
            c.fill(CGRect(origin: .zero, size: Self.size))
            StageArtwork.draw(work, size: Self.size, images: images, time: time, in: c)
        }
    }

    static func gif(_ work: Work, images: SignArtwork.Images) throws -> Data {
        let bytes = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(bytes, UTType.gif.identifier as CFString, Self.frames, nil)
        else { throw SignError.render }
        CGImageDestinationSetProperties(destination, [kCGImagePropertyGIFDictionary as String: [
            kCGImagePropertyGIFLoopCount as String: 0
        ]] as CFDictionary)
        for index in 0..<Self.frames {
            try autoreleasepool {
                let image = try Self.frame(work, images: images, time: Double(index) / Double(Self.fps))
                CGImageDestinationAddImage(destination, image, [kCGImagePropertyGIFDictionary as String: [
                    kCGImagePropertyGIFDelayTime as String: 1.0 / Double(Self.fps)
                ]] as CFDictionary)
            }
        }
        guard CGImageDestinationFinalize(destination) else { throw SignError.render }
        return bytes as Data
    }

    static func movie(_ work: Work, images: SignArtwork.Images, url: URL) async throws {
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        let width = Int(Self.size.width), height = Int(Self.size.height)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height
        ])
        let frames = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width, kCVPixelBufferHeightKey as String: height,
            kCVPixelBufferCGImageCompatibilityKey as String: true
        ])
        guard writer.canAdd(input) else { throw SignError.render }
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? SignError.render }
        writer.startSession(atSourceTime: .zero)
        do {
            for index in 0..<Self.frames {
                var waits = 0
                while !input.isReadyForMoreMediaData {
                    try Task.checkCancellation()
                    guard writer.status == .writing, waits < 500 else { throw writer.error ?? SignError.render }
                    waits += 1
                    try await Task.sleep(for: .milliseconds(10))
                }
                try autoreleasepool {
                    guard let pool = frames.pixelBufferPool else { throw SignError.render }
                    var pixel: CVPixelBuffer?
                    guard CVPixelBufferPoolCreatePixelBuffer(nil, pool, &pixel) == kCVReturnSuccess, let pixel
                    else { throw SignError.render }
                    let image = try Self.frame(work, images: images, time: Double(index) / Double(Self.fps))
                    CVPixelBufferLockBaseAddress(pixel, [])
                    defer { CVPixelBufferUnlockBaseAddress(pixel, []) }
                    guard let context = CGContext(data: CVPixelBufferGetBaseAddress(pixel), width: width, height: height, bitsPerComponent: 8,
                        bytesPerRow: CVPixelBufferGetBytesPerRow(pixel), space: Swatch.space,
                        bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
                    else { throw SignError.render }
                    context.draw(image, in: CGRect(origin: .zero, size: Self.size))
                    guard frames.append(pixel, withPresentationTime: CMTime(value: Int64(index), timescale: Self.fps))
                    else { throw writer.error ?? SignError.render }
                }
            }
            input.markAsFinished()
            await writer.finishWriting()
            guard writer.status == .completed else { throw writer.error ?? SignError.render }
        } catch {
            writer.cancelWriting()
            throw error
        }
    }
}
