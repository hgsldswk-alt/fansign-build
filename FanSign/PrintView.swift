import Photos
import QuickLook
import SwiftUI
import UniformTypeIdentifiers

enum PlatformFiles {
    static func read(_ url: URL, limit: Int) throws -> Data {
        let used = url.startAccessingSecurityScopedResource()
        defer { if used { url.stopAccessingSecurityScopedResource() } }
        let info = try url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
        guard info.isRegularFile == true, let size = info.fileSize, size <= limit else { throw SignError.tooLarge }
        let bytes = try Data(contentsOf: url, options: .mappedIfSafe)
        guard bytes.count <= limit else { throw SignError.tooLarge }
        return bytes
    }

    static func openPackage(_ url: URL) throws -> SharedWork {
        try SharedWork.read(Self.read(url, limit: 34_000_000))
    }

    static func savePhotos(_ data: [Data]) async throws {
        var status = PHPhotoLibrary.authorizationStatus(for: .addOnly)
        if status == .notDetermined { status = await PHPhotoLibrary.requestAuthorization(for: .addOnly) }
        guard status == .authorized || status == .limited else { throw SignError.photos }
        try await PHPhotoLibrary.shared().performChanges {
            for bytes in data {
                let request = PHAssetCreationRequest.forAsset()
                request.addResource(with: .photo, data: bytes, options: nil)
            }
        }
    }
}

struct PrintView: View {
    @EnvironmentObject private var workspace: Workspace
    @Binding var work: Work
    let close: () -> Void
    let stage: () -> Void
    let share: () -> Void
    let adjust: () -> Void
    @State private var extras = false
    @State private var colors = false
    @State private var imageOptions = false
    @State private var exported: [URL] = []
    @State private var denied = false
    @State private var didExportPDF = false
    @State private var pageIndex = 0
    @State private var saving = false

    private var paths: LetterPaths { Lettering.paths(for: self.work) }
    private var plan: PagePlan {
        PagePlan(work: self.work, content: Output.bounds(self.work, paths: self.paths, images: self.workspace.artwork(self.work)))
    }

    var body: some View {
        VStack(spacing: 6) {
            ScreenHeader(title: "print.title", badge: "print.actual", close: self.close).padding(.horizontal, 14)
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    self.selectors
                    self.proof
                    self.colorCard
                    if self.colors { self.colorControls }
                    self.instructions
                    HStack(spacing: 7) {
                        SignAction(key: "print.save", id: "save-pdf") { self.export(.pdf) }
                        SignAction(key: "print.image", id: "image-options", tone: .soft) { self.imageOptions.toggle() }
                    }.disabled(self.saving || self.plan.tiles.isEmpty || self.work.unfinished)
                    if self.imageOptions { self.imageChoices }
                    self.states
                    Button(action: self.share) {
                        HStack(spacing: 8) {
                            Text("share.slot".localized).font(.caption2.weight(.heavy)).foregroundStyle(.secondary)
                                .frame(width: 40, height: 40)
                                .background(blush.opacity(0.45), in: RoundedRectangle(cornerRadius: 8))
                            VStack(alignment: .leading, spacing: 3) {
                                Text("share.title".localized).font(.subheadline.weight(.heavy))
                                Text(ShareArtwork.tags).font(.caption).foregroundStyle(.secondary)
                            }.frame(maxWidth: .infinity, alignment: .leading)
                            MarkerIcon(name: "arrow.up.right", color: rose)
                        }.padding(8).signCard()
                            .overlay { RoundedRectangle(cornerRadius: 17).strokeBorder(LinearGradient(colors: [rose, blush], startPoint: .topLeading, endPoint: .bottomTrailing)) }
                    }.buttonStyle(.plain).accessibilityIdentifier("work-share")
                    SignAction(key: "stage.full", id: "print-stage", icon: "arrow.up.left.and.arrow.down.right",
                               tone: .dark, action: self.stage)
                    if self.saving { ProgressView().accessibilityIdentifier("export-progress") }
                }.padding(.horizontal, 14).padding(.bottom, 9)
            }.accessibilityIdentifier("print-scroll")
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("print-screen")
        .allowsHitTesting(!self.saving)
        .onChange(of: self.work.paper) { _, _ in self.pageIndex = 0 }
        .sheet(item: self.$openedFile) { file in
            FilePreview(url: file.url)
        }
        .task {
            if Launch.value("-state") == "photos" { self.denied = true }
            if Launch.value("-state") == "done" { self.export(.pdf) }
        }
    }

    private var selectors: some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack {
                Text("print.store".localized).font(.subheadline.weight(.heavy))
                Spacer()
                ToolButton(icon: "ellipsis", key: "print.paper", id: "more-paper") { self.extras.toggle() }
            }
            HStack(spacing: 4) {
                ForEach(Store.allCases, id: \.self) { store in
                    self.option(store.key.localized, id: "store-" + store.rawValue, active: store == self.work.store) {
                        self.work.store = store
                    }
                }
            }
            HStack(spacing: 4) {
                ForEach([Paper.a4, .a3, .l, .tileA4], id: \.self) { paper in
                    self.option(paper.label, id: "paper-" + paper.rawValue, active: paper == self.work.paper) {
                        var copy = self.work
                        copy.paper = paper
                        if paper == .tileA4 { copy.landscapePaper = false }
                        self.work = copy
                    }
                }
            }
            if self.extras {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 3)) {
                    ForEach([Paper.b4, .b5, .twoL, .letter, .tileB4, .tileLetter], id: \.self) { paper in
                        self.option(paper.label, id: "paper-" + paper.rawValue, active: paper == self.work.paper) {
                            self.work.paper = paper
                        }
                    }
                }
                Toggle("print.landscape".localized, isOn: self.$work.landscapePaper).accessibilityIdentifier("landscape-paper")
                Toggle("print.ink".localized, isOn: self.$work.inkSaver).accessibilityIdentifier("ink-saver")
                Toggle("print.marks".localized, isOn: self.$work.cropMarks).accessibilityIdentifier("print-cut-marks")
            }
        }
    }

    private var proof: some View {
        let plan = self.plan
        let tile = plan.tiles.isEmpty ? nil : plan.tiles[min(self.pageIndex, plan.tiles.count - 1)]
        let paths = self.paths
        let artwork = self.workspace.artwork(self.work)
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(self.work.paper.label + " · " + "print.actual".localized).font(.subheadline.weight(.heavy))
                Spacer()
                if plan.tiles.count > 1 {
                    ToolButton(icon: "chevron.left", key: "action.back", id: "page-prev") { self.pageIndex = max(0, self.pageIndex - 1) }
                }
                Pill(title: "\(tile?.number ?? 0) / \(plan.tiles.count)")
                if plan.tiles.count > 1 {
                    ToolButton(icon: "chevron.right", key: "action.next", id: "page-next") {
                        self.pageIndex = min(plan.tiles.count - 1, self.pageIndex + 1)
                    }
                }
            }
            Canvas { graphics, size in
                guard let tile else {
                    let outline = CGRect(x: size.width * 0.12, y: size.height * 0.12,
                                         width: size.width * 0.76, height: size.height * 0.76)
                    graphics.stroke(Path(roundedRect: outline, cornerRadius: 8), with: .color(berry.opacity(0.5)),
                                    style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                    graphics.draw(Image(systemName: "ruler"), at: CGPoint(x: size.width / 2, y: size.height / 2))
                    return
                }
                let scale = min(size.width / plan.paper.width, size.height / plan.paper.height)
                graphics.withCGContext { context in
                    context.translateBy(x: (size.width - plan.paper.width * scale) / 2,
                                        y: (size.height + plan.paper.height * scale) / 2)
                    context.scaleBy(x: scale, y: -scale)
                    try? Output.page(self.work, plan: plan, tile: tile, paths: paths, images: artwork, in: context, guides: true)
                }
            }
            .frame(width: self.work.landscapePaper ? 239 : 154, height: 159)
            .frame(maxWidth: .infinity)
            .accessibilityLabel("print.paper".localized).accessibilityIdentifier("print-proof")
            Text("\(self.work.board.width.formatted()) × \(self.work.board.height.formatted()) mm · " + "print.safe".localized
                 + " \(plan.safe.width.formatted()) × \(plan.safe.height.formatted()) mm")
                .font(.caption2).foregroundStyle(.secondary)
            if plan.tiles.count > 1 {
                Text("print.overlap".localized).font(.caption2).foregroundStyle(.secondary)
            }
        }.padding(9).background(stagePink, in: RoundedRectangle(cornerRadius: 15))
    }

    private var instructions: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(self.work.store.instructions)
            if self.work.paper.photo { Text("print.photoNote".localized) }
        }.font(.caption).foregroundStyle(.secondary).accessibilityIdentifier("store-instructions")
    }

    private var colorCard: some View {
        Button { self.colors.toggle() } label: {
            HStack {
                MarkerIcon(name: "circle.lefthalf.filled", color: gold)
                VStack(alignment: .leading, spacing: 2) {
                    Text("color.title".localized).font(.subheadline.weight(.heavy))
                    Text("color.estimate".localized).font(.caption2).foregroundStyle(.secondary)
                }.frame(maxWidth: .infinity, alignment: .leading)
                VStack(spacing: 3) {
                    ForEach([self.work.style.fill, self.work.style.second], id: \.self) { color in
                        HStack(spacing: 3) {
                            self.sample(color)
                            self.sample(ColorProof.safe(color, store: self.work.store, paper: self.work.paper))
                        }
                    }
                }
            }.padding(8).signCard()
        }.buttonStyle(.plain).accessibilityIdentifier("print-color")
    }

    private var colorControls: some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle("color.safe".localized, isOn: self.$work.safeColors).accessibilityIdentifier("color-safe")
            Text("color.note".localized).font(.caption).foregroundStyle(.secondary)
            SignAction(key: "color.strip", id: "test-strip", tone: .soft) { self.export(.strip) }.disabled(self.saving)
        }.padding(9).signCard()
    }

    private var imageChoices: some View {
        VStack(spacing: 4) {
            SignAction(key: "print.png", id: "save-png", icon: "folder", tone: .soft) { self.export(.png) }
            SignAction(key: "print.jpeg", id: "save-jpeg", icon: "folder", tone: .soft) { self.export(.jpeg) }
            SignAction(key: "print.photos", id: "save-photos", icon: "photo", tone: .soft) { self.export(.photos) }
        }.padding(6).signCard()
    }

    @ViewBuilder private var states: some View {
        let available = self.exported.isEmpty ? self.workspace.lastOutput(self.work) : self.exported
        if !self.work.board.usable {
            StateCard(state: .size, id: "unknown-size", actionKey: "print.custom", action: self.adjust)
        } else if self.plan.tiles.count > 1 {
            StateCard(state: .paper, id: "change-a3",
                      title: self.work.paper == .a4 ? nil : String(format: "state.paperOther".localized, self.work.paper.label),
                      actionKey: self.work.paper == .a4 ? "print.changeA3" : "print.custom") {
                if self.work.paper == .a4 { self.work.paper = .a3; self.work.landscapePaper = true }
                else { self.adjust() }
            }
        }
        if self.denied {
            StateCard(state: .photos, id: "fallback-files", actionKey: "print.files") { self.export(.png) }
        }
        if !available.isEmpty {
            VStack(alignment: .leading, spacing: 3) {
                StateCard(state: .done, id: "open-exported",
                          title: self.didExportPDF ? String(format: "state.pdfDone".localized, self.work.paper.label) : nil,
                          actionKey: "print.open") { self.open(available[0]) }
                ShareLink(items: available) {
                    Label("print.shareFile".localized, systemImage: "square.and.arrow.up").frame(minHeight: 44)
                }.accessibilityIdentifier("share-exported")
                if available.contains(where: { ((try? $0.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) > 8_000_000 }) {
                    Text("print.capacity".localized).font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }

    private func open(_ url: URL) {
        self.openedFile = OpenedFile(url: url)
    }

    @State private var openedFile: OpenedFile?
    private struct OpenedFile: Identifiable { let url: URL; var id: URL { self.url } }

    private func sample(_ color: UInt32) -> some View {
        RoundedRectangle(cornerRadius: 3).fill(Color(cgColor: Swatch.color(color))).frame(width: 15, height: 14)
    }

    private func option(_ title: String, id: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.caption.weight(.heavy)).lineLimit(1).minimumScaleFactor(0.58)
                .foregroundStyle(active ? berry : ink).frame(maxWidth: .infinity, minHeight: 44)
                .background(active ? blush : .white, in: RoundedRectangle(cornerRadius: 8)).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityIdentifier(id).accessibilityAddTraits(active ? .isSelected : [])
    }

    private enum Format: Equatable { case pdf, png, jpeg, photos, strip }

    private func export(_ format: Format) {
        guard !self.saving, format == .strip || (!self.work.unfinished && self.workspace.canApply(self.work)) else { return }
        self.saving = true
        let work = self.work
        let folders = self.workspace.folders
        let images = self.workspace.artwork(work)
        Task {
            defer { self.saving = false }
            var saved: [URL] = []
            do {
                saved = try await Task.detached { () throws -> [URL] in
                    var files: [URL] = []
                    do {
                        switch format {
                        case .strip, .pdf: files.append(try folders.output(Output.makePDF(work: work, images: images, swatches: format == .strip), ext: "pdf"))
                        default:
                            let paths = Lettering.paths(for: work)
                            let plan = PagePlan(work: work, content: Output.bounds(work, paths: paths, images: images))
                            guard !plan.tiles.isEmpty else { throw SignError.tooLarge }
                            let jpeg = format == .jpeg || (format == .photos && work.paper.photo)
                            for tile in plan.tiles {
                                try autoreleasepool {
                                    let bytes = try Output.pageImage(work: work, plan: plan, tile: tile, paths: paths, images: images, jpeg: jpeg)
                                    files.append(try folders.output(bytes, ext: jpeg ? "jpg" : "png", page: tile.number))
                                }
                            }
                        }
                        return files
                    } catch {
                        for file in files { try? FileManager.default.removeItem(at: file) }
                        throw error
                    }
                }.value
                if format == .photos {
                    if Launch.value("-state") == "photos" { throw SignError.photos }
                    try await PlatformFiles.savePhotos(saved.map { try Data(contentsOf: $0) })
                }
                if format != .strip {
                    self.work = try self.workspace.markExport(work, urls: saved, pdf: format == .pdf)
                }
                self.denied = false
                self.didExportPDF = format == .pdf
                self.exported = saved
                if format != .strip { self.workspace.notice = nil }
            } catch {
                for url in saved { try? FileManager.default.removeItem(at: url) }
                if (error as? SignError) == .photos { self.denied = true }
                else { self.workspace.notice = error.localizedDescription }
            }
        }
    }
}

struct FilePreview: UIViewControllerRepresentable {
    let url: URL
    func makeCoordinator() -> Provider { Provider(self.url) }
    func makeUIViewController(context: Context) -> QLPreviewController {
        let controller = QLPreviewController()
        controller.dataSource = context.coordinator
        return controller
    }
    func updateUIViewController(_ controller: QLPreviewController, context: Context) {}
    final class Provider: NSObject, QLPreviewControllerDataSource {
        let url: URL
        init(_ url: URL) { self.url = url }
        func numberOfPreviewItems(in controller: QLPreviewController) -> Int { 1 }
        func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> any QLPreviewItem { self.url as NSURL }
    }
}
