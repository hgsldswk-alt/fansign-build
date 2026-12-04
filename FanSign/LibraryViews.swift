import AVFoundation
import StoreKit
import SwiftUI
import UIKit
import UniformTypeIdentifiers
import VisionKit

struct SettingsView: View {
    @EnvironmentObject private var workspace: Workspace
    @EnvironmentObject private var purchases: Purchases
    @Environment(\.openURL) private var openURL
    let close: () -> Void
    let exchange: () -> Void
    private let email = "2522855586@qq.com"

    var body: some View {
        VStack(spacing: 6) {
            ScreenHeader(title: "settings.title", close: self.close).padding(.horizontal, 14)
            ScrollView {
                VStack(spacing: 10) {
                    if !self.workspace.archive.pro {
                        SignAction(key: "purchase.title", id: "settings-purchase", icon: "star.fill") { self.workspace.paywall = true }
                    }
                    Button { Task { await self.purchases.restore(self.workspace) } } label: {
                        CardRow(title: "purchase.restore".localized, detail: self.purchases.message ?? "", icon: "arrow.clockwise", color: cyan)
                    }.buttonStyle(.plain).accessibilityIdentifier("settings-restore")
                    Button(action: self.exchange) {
                        CardRow(title: "import.title".localized, icon: "square.and.arrow.down", color: gold)
                    }.buttonStyle(.plain).accessibilityIdentifier("settings-import")
                    ForEach(Store.allCases, id: \.self) { store in
                        CardRow(title: store.key.localized, detail: store.instructions, icon: "printer", color: gold)
                    }
                    Button(action: self.contact) {
                        CardRow(title: "settings.contact".localized, detail: "settings.feedback".localized + " " + self.email,
                                icon: "envelope.fill", color: rose)
                    }.buttonStyle(.plain).accessibilityIdentifier("settings-contact")
                    Text(Launch.version).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }.padding(14)
            }
        }.accessibilityElement(children: .contain).accessibilityIdentifier("settings-screen")
    }

    private func contact() {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&=+#")
        let subject = ("Fan Sign Maker " + Launch.version + " Feedback").addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
        guard let url = URL(string: "mailto:" + self.email + "?subject=" + subject) else { return }
        self.openURL(url) { accepted in
            if !accepted {
                UIPasteboard.general.string = self.email
                self.workspace.notice = "settings.addressCopied".localized
            }
        }
    }
}

struct Paywall: View {
    @EnvironmentObject private var workspace: Workspace
    @EnvironmentObject private var purchases: Purchases

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 13) {
                ScreenHeader(title: "purchase.title", badge: "purchase.once") { self.workspace.paywall = false }
                Image("UchiwaHero").resizable().scaledToFit().frame(height: 174).frame(maxWidth: .infinity)
                    .padding(10).background(ink, in: RoundedRectangle(cornerRadius: 17)).accessibilityHidden(true)
                if let capability = self.workspace.premiumReason {
                    Text(capability.key.localized).font(.title3.weight(.heavy)).accessibilityIdentifier("tier-reason")
                }
                CardRow(title: "purchase.free".localized, detail: "purchase.freeDetail".localized, icon: "checkmark", color: cyan)
                CardRow(title: "purchase.once".localized, detail: "purchase.proDetail".localized, icon: "sparkle", color: gold)
                let price = self.purchases.product?.displayPrice ?? (Locale.current.language.languageCode?.identifier == "ja" ? "¥400" : "US$2.99")
                Button { Task { await self.purchases.buy(self.workspace) } } label: {
                    Text("purchase.buy".localized + " · " + price)
                        .font(.headline.weight(.heavy)).foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .background(rose, in: RoundedRectangle(cornerRadius: 14)).contentShape(Rectangle())
                }.buttonStyle(.plain).disabled(self.purchases.busy).accessibilityIdentifier("purchase-buy")
                SignAction(key: "purchase.restore", id: "restore-purchase", tone: .soft) {
                    Task { await self.purchases.restore(self.workspace) }
                }.disabled(self.purchases.busy)
                SignAction(key: "purchase.dismiss", id: "dismiss-paywall", tone: .soft) { self.workspace.paywall = false }
                if let message = self.purchases.message { Text(message).font(.caption).foregroundStyle(.secondary) }
            }.padding(14)
        }.background(warm.ignoresSafeArea()).accessibilityElement(children: .contain).accessibilityIdentifier("paywall-screen")
            .task { await self.purchases.load() }
    }
}

struct WorksView: View {
    @EnvironmentObject private var workspace: Workspace
    let close: () -> Void
    let open: (Work) -> Void
    let share: (Work) -> Void
    let exchange: () -> Void
    @State private var favorites = false
    @State private var event = ""
    @State private var copyEvent = ""
    @State private var selection: Set<UUID> = []
    @State private var batch = false
    @State private var working = false
    @State private var preflight: [String] = []
    @State private var outputs: [URL] = []

    private var visible: [Work] {
        self.workspace.archive.works.filter {
            (!self.favorites || $0.favorite) && (self.event.isEmpty || $0.event == self.event)
        }.sorted { $0.modified > $1.modified }
    }

    var body: some View {
        VStack(spacing: 5) {
            ScreenHeader(title: "home.works", close: self.close).padding(.horizontal, 14)
            ScrollView {
                VStack(alignment: .leading, spacing: 9) {
                    HStack {
                        PillButton(title: "works.favorite".localized, id: "filter-favorites", selected: self.favorites) { self.favorites.toggle() }
                        Picker("editor.event".localized, selection: self.$event) {
                            Text("works.all".localized).tag("")
                            ForEach(Array(Set(self.workspace.archive.works.map(\.event).filter { !$0.isEmpty })).sorted(), id: \.self) {
                                Text($0).tag($0)
                            }
                        }.accessibilityIdentifier("filter-event")
                        Spacer()
                        ToolButton(icon: "square.and.arrow.down", key: "import.title", id: "works-import", action: self.exchange)
                        ToolButton(icon: "checklist", key: "cap.batch", id: "works-batch") { self.batch.toggle() }
                    }
                    ForEach(self.visible) { work in
                        HStack(spacing: 3) {
                            if self.batch {
                                ToolButton(icon: self.selection.contains(work.id) ? "checkmark.circle.fill" : "circle",
                                           key: "works.select", id: "select-" + work.id.uuidString) { self.select(work.id) }
                            }
                            Button { self.open(work) } label: {
                                CardRow(title: work.name.isEmpty ? "home.draft".localized : work.name, detail: work.paper.label + " · " + work.event,
                                        icon: "doc.text.image", color: cyan)
                            }.buttonStyle(.plain).accessibilityIdentifier("work-" + work.id.uuidString)
                            ToolButton(icon: "plus.square.on.square", key: "works.copy", id: "copy-" + work.id.uuidString) {
                                self.open(self.workspace.duplicate(work))
                            }
                            ToolButton(icon: "square.and.arrow.up", key: "share.title", id: "share-" + work.id.uuidString) { self.share(work) }
                        }
                    }
                    if !self.event.isEmpty {
                        TextField("works.nextEvent".localized, text: self.$copyEvent)
                            .textFieldStyle(.roundedBorder).accessibilityIdentifier("copy-event-title")
                        SignAction(key: "works.eventCopy", id: "copy-event", tone: .soft) {
                            for work in self.visible { _ = self.workspace.duplicate(work, event: self.copyEvent) }
                            self.event = self.copyEvent; self.copyEvent = ""
                        }.disabled(self.copyEvent.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                    if self.batch { self.batchTools }
                }.padding(14)
            }.accessibilityIdentifier("works-scroll")
        }
    }

    private var batchTools: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("\(self.selection.count) / 20").font(.caption.monospacedDigit())
            SignAction(key: "batch.check", id: "batch-check", tone: .soft) { self.preflight = self.check() }
                .disabled(self.selection.isEmpty || self.working)
            ForEach(Array(self.preflight.enumerated()), id: \.offset) { _, line in
                Text(line).font(.caption).foregroundStyle(.secondary)
            }
            SignAction(key: "batch.save", id: "batch-save") { self.exportBatch() }
                .disabled(self.selection.isEmpty || self.working)
            if !self.outputs.isEmpty {
                ShareLink(items: self.outputs) {
                    Label("print.shareFile".localized, systemImage: "square.and.arrow.up").frame(minHeight: 44)
                }.accessibilityIdentifier("batch-share")
            }
        }.padding(10).signCard()
    }

    private var selected: [Work] { self.visible.filter { self.selection.contains($0.id) } }

    private func select(_ id: UUID) {
        if self.selection.contains(id) { self.selection.remove(id) }
        else if self.selection.count < 20 { self.selection.insert(id) }
    }

    private func check() -> [String] {
        self.selected.map { work in
            let plan = PagePlan(work: work, content: Output.bounds(work, paths: Lettering.paths(for: work), images: self.workspace.artwork(work)))
            let status = work.unfinished || plan.tiles.isEmpty ? "error.invalid" : plan.tiles.count > 1 ? "print.overlap" : "state.ready"
            let risk = Swatch.luminance(work.style.fill) > 0.7 && !work.safeColors ? " · " + "color.estimate".localized : ""
            return work.name + " · " + work.paper.label + " · " + status.localized + risk
        }
    }

    private func exportBatch() {
        guard self.workspace.canStart(.batch) else { return }
        let works = self.selected
        guard !works.isEmpty, works.allSatisfy({ !$0.unfinished && self.workspace.canApply($0) }) else { return }
        var previewLedger = self.workspace.archive.tastes
        for source in works {
            var work = source
            if let cap = previewLedger.blocked(for: work, pro: self.workspace.archive.pro) {
                self.workspace.gate(cap)
                return
            }
            do { try previewLedger.commit(&work, pro: self.workspace.archive.pro) }
            catch { self.workspace.notice = error.localizedDescription; return }
        }
        self.preflight = self.check()
        self.working = true
        let folders = self.workspace.folders
        let items = works.map { ($0, self.workspace.artwork($0)) }
        Task {
            defer { self.working = false }
            var urls: [[URL]] = [], success: [Work] = []
            for (work, art) in items {
                do {
                    let file = try await Task.detached {
                        try folders.output(Output.makePDF(work: work, images: art), ext: "pdf")
                    }.value
                    urls.append([file]); success.append(work)
                } catch { self.preflight.append(work.name + " · " + error.localizedDescription) }
            }
            guard !success.isEmpty else { return }
            do {
                try self.workspace.markBatch(success, urls: urls)
                self.outputs = urls.flatMap { $0 }
            } catch {
                for file in urls.flatMap({ $0 }) { try? FileManager.default.removeItem(at: file) }
                self.workspace.notice = error.localizedDescription
            }
        }
    }
}

struct LibraryView: View {
    @EnvironmentObject private var workspace: Workspace
    let work: Binding<Work>?
    let close: () -> Void
    let share: (LibraryItem) -> Void
    let exchange: () -> Void
    let apply: (LibraryItem) -> Void
    @State private var selected = LibraryKind.phrase
    @State private var presentingBuilder = false
    @State private var builder = Work()

    var body: some View {
        Group {
            if self.presentingBuilder { self.builderPage }
            else { self.catalog }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("library-screen")
    }

    private var catalog: some View {
        VStack(spacing: 6) {
            ScreenHeader(title: "home.library", close: self.close).padding(.horizontal, 14)
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Picker("home.library".localized, selection: self.$selected) {
                            ForEach(LibraryKind.allCases, id: \.self) { Text($0.key.localized).tag($0) }
                        }.accessibilityIdentifier("library-kind")
                        Spacer()
                        ToolButton(icon: "square.and.arrow.down", key: "import.title", id: "library-import", action: self.exchange)
                    }
                    SignAction(key: "library.create", id: "library-create", icon: "plus") {
                        guard self.workspace.canStart(self.selected.capability) else { return }
                        self.builder = self.work?.wrappedValue ?? Work()
                        self.presentingBuilder = true
                    }
                    if let work, self.selected != .sticker || !work.wrappedValue.stickers.isEmpty {
                        SignAction(key: "library.saveCurrent", id: "library-save-current", tone: .soft) {
                            self.save(work.wrappedValue)
                        }
                    }
                    ForEach(self.workspace.archive.library.filter { $0.kind == self.selected || self.work != nil }) { entry in
                        HStack {
                            Button { self.apply(entry) } label: {
                                CardRow(title: entry.name, detail: entry.kind.key.localized, icon: "sparkles", color: cyan,
                                        pill: "action.use".localized)
                            }.buttonStyle(.plain).accessibilityIdentifier("library-use-" + entry.id.uuidString)
                            ToolButton(icon: "square.and.arrow.up", key: "share.title", id: "library-share-" + entry.id.uuidString) { self.share(entry) }
                        }
                    }
                }.padding(14)
            }
        }
    }

    private var builderPage: some View {
        VStack {
            AdjustView(work: self.$builder, close: { self.presentingBuilder = false },
                       individualImageSave: false, allowsCustomColors: self.selected == .palette)
            SignAction(key: "action.save", id: "diy-save", icon: "checkmark") {
                if self.save(self.builder) { self.presentingBuilder = false }
            }.padding(.horizontal, 14)
        }.background(warm.ignoresSafeArea())
    }

    @discardableResult private func save(_ work: Work) -> Bool {
        let payload = self.workspace.share(kind: self.selected, source: work)
        guard self.workspace.canStart(self.selected.capability), self.workspace.canApply(payload.work) else { return false }
        if (self.selected == .sticker && work.stickers.isEmpty) || (self.selected == .phrase && work.unfinished) {
            self.workspace.notice = "error.invalid".localized
            return false
        }
        do { try self.workspace.saveLibrary(self.selected, source: work); return true }
        catch { self.workspace.notice = error.localizedDescription; return false }
    }
}

struct ShareView: View {
    @EnvironmentObject private var workspace: Workspace
    let source: Work
    let kind: LibraryKind
    let headline: Milestone?
    let close: () -> Void
    @State private var media = false
    @State private var qr = true
    @State private var ready: [URL] = []
    @State private var codeVisible = false
    @State private var sharing = false
    @State private var busy = false
    @State private var label = ""
    @State private var shareText = ShareArtwork.tags

    private var payload: SharedWork {
        var source = self.source
        source.title = self.label
        return self.workspace.share(kind: self.kind, source: source, includeMedia: self.media)
    }

    var body: some View {
        VStack(spacing: 5) {
            ScreenHeader(title: "share.title", close: self.close).padding(.horizontal, 14)
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    SignPreview(work: self.payload.work, images: self.media ? self.workspace.artwork(self.source) : [:])
                        .frame(height: 220).padding(10).background(ink, in: RoundedRectangle(cornerRadius: 17))
                    TextField("editor.name".localized, text: self.$label).textFieldStyle(.roundedBorder).accessibilityIdentifier("share-name")
                        .onChange(of: self.label) { _, label in if label.count > 80 { self.label = String(label.prefix(80)) } }
                    if self.source.stickers.contains(where: { $0.image != nil }) {
                        Toggle("share.media".localized, isOn: self.$media).accessibilityIdentifier("share-media")
                    }
                    if self.workspace.archive.pro { Toggle("share.qr".localized, isOn: self.$qr).accessibilityIdentifier("share-qr-toggle") }
                    TextField("share.tags".localized, text: self.$shareText).textFieldStyle(.roundedBorder).accessibilityIdentifier("share-tags")
                    if let code = StyleCode.encode(self.payload) {
                        HStack(spacing: 6) {
                            SignAction(key: "share.code", id: "share-copy-code", tone: .soft) {
                                UIPasteboard.general.string = code
                                self.workspace.notice = "share.copied".localized
                            }
                            SignAction(key: "share.qr", id: "share-code-qr", tone: .soft) { self.codeVisible.toggle() }
                        }
                        if self.codeVisible, let image = ShareArtwork.qr(code) {
                            Image(decorative: image, scale: 1).resizable().interpolation(.none)
                                .frame(width: 170, height: 170).padding(12).background(.white)
                                .accessibilityLabel("share.readStyle".localized)
                            ShareLink(item: code).accessibilityIdentifier("share-style-code")
                        }
                    } else { Text("share.packageNote".localized).font(.caption).foregroundStyle(.secondary) }
                    SignAction(key: "share.image", id: "share-image", icon: "square.and.arrow.up") { self.prepare("png") }
                    HStack {
                        SignAction(key: "share.package", id: "share-package", tone: .soft) { self.prepare("fansign") }
                        SignAction(key: "share.style", id: "share-style-only", tone: .soft) { self.prepare("style") }
                    }
                    HStack {
                        SignAction(key: "share.gif", id: "share-gif", tone: .soft) { self.prepare("gif") }
                        SignAction(key: "share.mp4", id: "share-mp4", tone: .soft) { self.prepare("mp4") }
                    }
                    if self.busy { ProgressView().accessibilityIdentifier("share-progress") }
                    if ShareArtwork.storeURL == nil {
                        Text("share.placeholder".localized).font(.caption).foregroundStyle(.secondary)
                    }
                }.padding(14).disabled(self.busy)
            }
        }.accessibilityElement(children: .contain).accessibilityIdentifier("share-screen")
            .sheet(isPresented: self.$sharing) {
                ActivitySheet(items: self.ready.map { $0 as Any } + [self.shareText as Any])
            }
            .task { if self.label.isEmpty { self.label = self.source.title } }
    }

    private func prepare(_ kind: String) {
        guard !self.busy else { return }
        self.busy = true
        let work = self.payload
        let source = self.source
        let folders = self.workspace.folders
        let images = self.media ? self.workspace.artwork(source) : [:]
        let shouldCode = !self.workspace.archive.pro || self.qr
        let label = self.headline.map { ("milestone." + $0.rawValue).localized } ?? (self.label.isEmpty ? "app.title".localized : self.label)
        var dynamic = work.work
        if dynamic.screenMode == .still { dynamic.screenMode = .scroll }
        let motion = dynamic
        let onlyStyle = self.workspace.share(kind: .style, source: source, includeMedia: false)
        Task {
            defer { self.busy = false }
            do {
                self.ready = try await Task.detached {
                    switch kind {
                    case "fansign": return [try folders.output(work.data(), ext: "fansign")]
                    case "style": return [try folders.output(onlyStyle.data(), ext: "fansign")]
                    case "gif": return [try folders.output(StageExport.gif(motion, images: images), ext: "gif")]
                    case "mp4":
                        try folders.prepare()
                        let url = folders.exports.appendingPathComponent("FanSign-" + UUID().uuidString + ".mp4")
                        do { try await StageExport.movie(motion, images: images, url: url); return [url] }
                        catch { try? FileManager.default.removeItem(at: url); throw error }
                    default:
                        let download = ShareArtwork.storeURL != nil
                        let card = try ShareArtwork.card(work.work, images: images, label: label,
                                                         includeCode: shouldCode && download, importCode: StyleCode.encode(work))
                        let url = try folders.output(card, ext: "png")
                        if !work.images.isEmpty || StyleCode.encode(work) == nil {
                            return [url, try folders.output(work.data(), ext: "fansign")]
                        }
                        return [url]
                    }
                }.value
                self.sharing = true
            } catch { self.workspace.notice = error.localizedDescription }
        }
    }
}

struct ActivitySheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: self.items, applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

struct ImportView: View {
    @EnvironmentObject private var workspace: Workspace
    @Binding var preview: SharedWork?
    let close: () -> Void
    @State private var code = ""
    @State private var files = false
    @State private var scan = false
    @State private var result: String?

    var body: some View {
        VStack(spacing: 6) {
            ScreenHeader(title: "import.title", close: self.close).padding(.horizontal, 14)
            ScrollView {
                VStack(alignment: .leading, spacing: 9) {
                    if let work = self.preview {
                        let images = work.images.compactMapValues(SafeImage.decode)
                        SignPreview(work: work.work, images: images).frame(height: 235)
                            .background(ink, in: RoundedRectangle(cornerRadius: 17))
                            .accessibilityIdentifier("incoming-preview")
                        CardRow(title: work.work.name, detail: work.kind.key.localized, icon: "square.and.arrow.down", color: cyan)
                        SignAction(key: "import.add", id: "import-confirm", icon: "plus") {
                            do {
                                let imported = try self.workspace.importItem(work)
                                self.result = (imported.inserted ? "import.added" : "import.duplicate").localized
                                self.preview = nil
                            } catch { self.workspace.notice = error.localizedDescription }
                        }
                    } else {
                        TextField("share.code".localized, text: self.$code, axis: .vertical)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                            .textFieldStyle(.roundedBorder).accessibilityIdentifier("input-style-code")
                        HStack(spacing: 6) {
                            SignAction(key: "import.paste", id: "paste-code", tone: .soft) {
                                self.code = String((UIPasteboard.general.string ?? "").prefix(301))
                                self.readCode()
                            }
                            SignAction(key: "import.preview", id: "preview-code") { self.readCode() }
                        }
                        SignAction(key: "import.file", id: "open-fansign-file", icon: "folder", tone: .soft) { self.files = true }
                        SignAction(key: "import.scan", id: "scan-code", icon: "qrcode.viewfinder", tone: .soft) {
                            Task {
                                guard DataScannerViewController.isSupported else { self.workspace.notice = SignError.camera.localizedDescription; return }
                                let authorized = await AVCaptureDevice.requestAccess(for: .video)
                                if authorized && DataScannerViewController.isAvailable { self.scan = true }
                                else { self.workspace.notice = SignError.camera.localizedDescription }
                            }
                        }
                        if let result = self.result { Text(result).font(.caption).accessibilityIdentifier("import-result") }
                    }
                }.padding(14)
            }
        }
        .fileImporter(isPresented: self.$files, allowedContentTypes: [.fanSign]) { result in
            do { self.preview = try PlatformFiles.openPackage(result.get()) }
            catch { self.workspace.notice = error.localizedDescription }
        }
        .sheet(isPresented: self.$scan) {
            VStack {
                ScreenHeader(title: "import.scan") { self.scan = false }.padding()
                ScannerView { value in
                    self.scan = false
                    self.code = value
                    self.readCode()
                }
            }.background(warm)
        }
    }

    private func readCode() {
        do { self.preview = try StyleCode.decode(self.code.trimmingCharacters(in: .whitespacesAndNewlines)) }
        catch { self.workspace.notice = SignError.invalid.localizedDescription }
    }
}

struct ScannerView: UIViewControllerRepresentable {
    let received: (String) -> Void

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let scanner = DataScannerViewController(recognizedDataTypes: [.barcode(symbologies: [.qr])])
        scanner.delegate = context.coordinator
        try? scanner.startScanning()
        return scanner
    }
    func updateUIViewController(_ controller: DataScannerViewController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(self.received) }
    static func dismantleUIViewController(_ controller: DataScannerViewController, coordinator: Coordinator) { controller.stopScanning() }

    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        let received: (String) -> Void
        init(_ received: @escaping (String) -> Void) { self.received = received }
        func dataScanner(_ scanner: DataScannerViewController, didAdd addedItems: [RecognizedItem], allItems: [RecognizedItem]) {
            for item in addedItems {
                if case .barcode(let barcode) = item, let string = barcode.payloadStringValue,
                   string.hasPrefix(StyleCode.prefix) {
                    scanner.stopScanning()
                    self.received(string)
                    return
                }
            }
        }
    }
}
