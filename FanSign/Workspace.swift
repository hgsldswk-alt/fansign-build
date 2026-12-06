import Combine
import CoreText
import StoreKit
import UIKit

struct TasteLedger: Codable, Equatable {
    private(set) var spent: Set<Capability> = []

    func blocked(for work: Work, pro: Bool) -> Capability? {
        guard !pro else { return nil }
        return Capability.allCases.first { self.spent.contains($0) && !work.approved($0) }
    }

    mutating func commit(_ work: inout Work, extra: Set<Capability> = [], pro: Bool) throws {
        let required = Set(Capability.allCases.filter { !work.approved($0) }).union(extra)
        if !pro, !required.isDisjoint(with: self.spent) { throw SignError.premium }
        if !pro { self.spent.formUnion(required) }
        for item in required { work.approve(item) }
    }
}

enum Milestone: String, Codable { case ten, firstPrint }

struct Progress: Codable {
    var created: Set<UUID> = []
    var exportCount = 0
    var requested: Set<String> = []
    var milestones: Set<Milestone> = []
    var pending: [Milestone] = []

    mutating func didCreate(_ id: UUID) {
        self.created.insert(id)
        if self.created.count >= 10 { self.signal(.ten) }
    }

    mutating func didExport(pdf: Bool) {
        self.exportCount += 1
        if pdf { self.signal(.firstPrint) }
    }

    mutating func requestRating(version: String) -> Bool {
        guard self.exportCount >= 3 else { return false }
        return self.requested.insert(version).inserted
    }

    private mutating func signal(_ milestone: Milestone) {
        if self.milestones.insert(milestone).inserted { self.pending.append(milestone) }
    }
}

struct Archive: Codable {
    var works: [Work] = []
    var library: [LibraryItem] = []
    var last: UUID?
    var stage: Work?
    var tastes = TasteLedger()
    var firstLaunchSeen = false
    var pro = false
    var importIndex: [String: UUID] = [:]
    var progress = Progress()
    var outputs: [String: [String]] = [:]
    var fonts: [String] = []
}

enum Launch {
    static let arguments = ProcessInfo.processInfo.arguments
    #if DEBUG
    static let testing = Self.arguments.contains("-seed") || Self.arguments.contains("-ui-testing")
    #else
    static let testing = false
    #endif
    static func value(_ flag: String) -> String? {
        guard Self.testing, let index = Self.arguments.firstIndex(of: flag),
              Self.arguments.indices.contains(index + 1) else { return nil }
        return Self.arguments[index + 1]
    }
    static var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0" }
}

@MainActor
final class Workspace: ObservableObject {
    @Published private(set) var archive = Archive()
    @Published var notice: String?
    @Published var paywall = false
    @Published var premiumReason: Capability?
    @Published var working = false
    @Published private(set) var imageRevision = 0
    let folders: LocalFolders
    private var imageCache: [String: CGImage] = [:]
    private var invalidArchive = false

    init(folders: LocalFolders = .live) {
        self.folders = Launch.testing ? .testing : folders
        if Launch.testing { self.seed() }
        else if FileManager.default.fileExists(atPath: self.folders.archive.path) {
            do { self.archive = try JSONDecoder().decode(Archive.self, from: Data(contentsOf: self.folders.archive)) }
            catch { self.invalidArchive = true; self.notice = SignError.file.localizedDescription }
        }
        self.registerFonts()
    }

    var latest: Work? {
        self.archive.works.first { $0.id == self.archive.last }
            ?? self.archive.works.max(by: { $0.modified < $1.modified })
    }

    func firstLaunch() {
        if Launch.testing {
            self.paywall = Launch.arguments.contains("-paywall")
            return
        }
        guard !self.archive.firstLaunchSeen, !self.archive.pro else { return }
        self.paywall = true
        self.change { $0.firstLaunchSeen = true }
    }

    func gate(_ capability: Capability) {
        self.premiumReason = capability
        self.paywall = true
    }

    func canStart(_ capability: Capability) -> Bool {
        if !self.archive.pro, self.archive.tastes.spent.contains(capability) {
            self.gate(capability)
            return false
        }
        return true
    }

    func canApply(_ work: Work) -> Bool {
        if let capability = self.archive.tastes.blocked(for: work, pro: self.archive.pro) {
            self.gate(capability)
            return false
        }
        return true
    }

    func start(_ text: String) -> Work {
        var work = Work()
        work.text = text
        if text.count < 4 { work.style.layout = .horizontal; work.phoneLayout = .horizontal }
        if text.count > 8 { work.style.heightMM = min(65, 490 / Double(text.count)) }
        self.autosave(work)
        return work
    }

    func autosave(_ work: Work) {
        self.change { archive in
            Self.upsert(work, in: &archive)
            if !work.unfinished, Capability.allCases.allSatisfy({ work.approved($0) }) { archive.stage = work }
        }
    }

    func duplicate(_ source: Work, event: String? = nil) -> Work {
        var work = source
        work.id = UUID()
        work.modified = .now
        if let event { work.event = event }
        self.autosave(work)
        return work
    }

    func setPro(_ value: Bool) {
        guard value != self.archive.pro else { return }
        self.change { $0.pro = value }
    }

    func persistResult(_ work: Work, extra: Set<Capability> = [], stage: Bool = false) throws -> Work {
        var next = self.archive, approved = work
        try next.tastes.commit(&approved, extra: extra, pro: next.pro)
        Self.upsert(approved, in: &next)
        if stage || !approved.unfinished { next.stage = approved }
        try self.save(next)
        return approved
    }

    func markExport(_ work: Work, urls: [URL], pdf: Bool, extra: Set<Capability> = []) throws -> Work {
        var draft = self.archive, result = work
        try draft.tastes.commit(&result, extra: extra, pro: draft.pro)
        Self.upsert(result, in: &draft)
        draft.stage = result
        draft.outputs[work.id.uuidString] = urls.map(\.lastPathComponent)
        draft.progress.didExport(pdf: pdf)
        try self.save(draft)
        return result
    }

    func markBatch(_ works: [Work], urls: [[URL]]) throws {
        var draft = self.archive
        for (i, work) in works.enumerated() {
            var final = work
            try draft.tastes.commit(&final, extra: i == 0 ? [.batch] : [], pro: draft.pro)
            Self.upsert(final, in: &draft, activate: false)
            draft.outputs[final.id.uuidString] = urls[i].map(\.lastPathComponent)
        }
        draft.progress.didExport(pdf: true)
        try self.save(draft)
    }

    func updateStage(_ stage: Work) {
        guard !stage.unfinished, Capability.allCases.allSatisfy({ stage.approved($0) }) else { return }
        self.change { archive in
            archive.stage = stage
            if let index = archive.works.firstIndex(where: { $0.id == stage.id }) {
                archive.works[index].screenMode = stage.screenMode
                archive.works[index].landscapeScreen = stage.landscapeScreen
                archive.works[index].mirrored = stage.mirrored
                archive.works[index].scrollSpeed = stage.scrollSpeed
                archive.works[index].phoneLayout = stage.phoneLayout
            }
        }
    }

    func lastOutput(_ work: Work) -> [URL] {
        (self.archive.outputs[work.id.uuidString] ?? []).compactMap {
            guard URL(fileURLWithPath: $0).lastPathComponent == $0 else { return nil }
            let url = self.folders.exports.appendingPathComponent($0)
            return FileManager.default.fileExists(atPath: url.path) ? url : nil
        }
    }

    func takeMilestone() -> Milestone? {
        guard let value = self.archive.progress.pending.first else { return nil }
        var next = self.archive
        next.progress.pending.removeFirst()
        do { try self.save(next); return value }
        catch { self.notice = error.localizedDescription; return nil }
    }

    func canRequestRating() -> Bool {
        guard !Launch.testing else { return false }
        var next = self.archive
        guard next.progress.requestRating(version: Launch.version) else { return false }
        do { try self.save(next); return true }
        catch { return false }
    }

    func imageData(for key: String) -> Data? {
        guard key.count == 64, key.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }) else { return nil }
        return try? Data(contentsOf: self.folders.images.appendingPathComponent(key + ".png"))
    }

    func attachImage(_ data: Data, to source: Work, sticker: Sticker, save: Bool = true) throws -> Work {
        var work = source
        guard work.stickers.count < 24 else { throw SignError.tooLarge }
        let key = SharedWork.hash(data)
        var image = sticker
        image.image = key
        work.stickers.append(image)
        try self.keepImage(data, key: key)
        return save ? try self.persistResult(work) : work
    }

    private func keepImage(_ data: Data, key: String) throws {
        try self.folders.prepare()
        let file = self.folders.images.appendingPathComponent(key + ".png")
        if !FileManager.default.fileExists(atPath: file.path) {
            try data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            self.imageRevision += 1
        }
    }

    func artwork(_ work: Work) -> SignArtwork.Images {
        var result: SignArtwork.Images = [:]
        for key in Set(work.stickers.compactMap(\.image)) {
            if let image = self.imageCache[key] { result[key] = image }
            else if let data = self.imageData(for: key), let image = SafeImage.decode(data) {
                if self.imageCache.count >= 20 { self.imageCache.removeAll(keepingCapacity: true) }
                self.imageCache[key] = image
                result[key] = image
            }
        }
        return result
    }

    func saveLibrary(_ kind: LibraryKind, source: Work) throws {
        var draft = self.archive
        var payload = self.share(kind: kind, source: source)
        try draft.tastes.commit(&payload.work, extra: [kind.capability], pro: draft.pro)
        draft.library.insert(.init(kind: kind, work: payload.work), at: 0)
        try self.save(draft)
    }

    func apply(_ entry: LibraryItem, to work: Work) -> Work {
        var output = work
        let source = entry.work
        switch entry.kind {
        case .phrase: output.text = source.text
        case .palette:
            output.style.fill = source.style.fill
            output.style.second = source.style.second
            output.style.gradient = source.style.gradient || source.style.effect == .gradient
            output.style.gradientAngle = source.style.gradientAngle
            output.board.background = source.board.background
            output.safeColors = source.safeColors
        case .sticker:
            if output.stickers.count < 24, var sticker = source.stickers.last {
                sticker.id = UUID()
                output.stickers.append(sticker)
            }
        case .style: output.style = source.style
        case .template:
            output = source
            output.id = work.id
            output.event = work.event
        }
        output.approvals.formUnion(source.approvals)
        if entry.kind == .sticker { output.approve(.image) }
        if entry.kind == .palette { output.approve(.gradient) }
        return output
    }

    func share(kind: LibraryKind, source: Work, includeMedia: Bool = true) -> SharedWork {
        var work = source
        switch kind {
        case .phrase: work = Work(text: source.text)
        case .palette:
            work = Work()
            work.style.fill = source.style.fill; work.style.second = source.style.second
            work.style.gradient = source.style.gradient || source.style.effect == .gradient
            work.style.gradientAngle = source.style.gradientAngle
            work.board.background = source.board.background
            work.safeColors = source.safeColors
        case .sticker:
            work = Work()
            work.stickers = Array(source.stickers.suffix(1))
        case .style: work = Work(style: source.style)
        case .template: break
        }
        work.title = source.title
        work.approvals = source.approvals
        if !includeMedia { work.stickers.removeAll { $0.image != nil } }
        var images: [String: Data] = [:]
        for key in work.stickers.compactMap(\.image) { images[key] = self.imageData(for: key) }
        return SharedWork(kind: kind, work: work, images: images)
    }

    func importItem(_ payload: SharedWork) throws -> (entry: LibraryItem, inserted: Bool) {
        let id = try payload.identity()
        if let previous = self.archive.importIndex[id],
           let entry = self.archive.library.first(where: { $0.id == previous }) { return (entry, false) }
        var result = payload.work
        result.id = UUID(); result.modified = .now; result.approvals = []
        for capability in Capability.allCases { result.approve(capability) }
        for (image, data) in payload.images { try self.keepImage(data, key: image) }
        let item = LibraryItem(kind: payload.kind, work: result)
        var next = self.archive
        next.library.insert(item, at: 0)
        next.importIndex[id] = item.id
        try self.save(next)
        return (item, true)
    }

    func installFont(_ url: URL) throws -> String {
        let permitted = url.startAccessingSecurityScopedResource()
        defer { if permitted { url.stopAccessingSecurityScopedResource() } }
        guard ["ttf", "otf"].contains(url.pathExtension.lowercased()),
              (try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? Int.max) <= 15_000_000,
              let descriptors = CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor],
              let first = descriptors.first,
              let name = CTFontDescriptorCopyAttribute(first, kCTFontNameAttribute) as? String else { throw SignError.invalid }
        try self.folders.prepare()
        let data = try Data(contentsOf: url)
        let file = self.folders.fonts.appendingPathComponent(SharedWork.hash(data) + "." + url.pathExtension.lowercased())
        try data.write(to: file, options: .atomic)
        let registered = CTFontManagerRegisterFontsForURL(file as CFURL, .process, nil)
        guard registered || UIFont(name: name, size: 20) != nil else { throw SignError.invalid }
        var next = self.archive
        if !next.fonts.contains(name) { next.fonts.append(name); try self.save(next) }
        return name
    }

    private func registerFonts() {
        let files = (try? FileManager.default.contentsOfDirectory(at: self.folders.fonts, includingPropertiesForKeys: nil)) ?? []
        for file in files { CTFontManagerRegisterFontsForURL(file as CFURL, .process, nil) }
    }

    private func save(_ draft: Archive) throws {
        guard !self.invalidArchive else { throw SignError.file }
        try self.folders.prepare()
        let bytes = try JSONEncoder().encode(draft)
        try bytes.write(to: self.folders.archive, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        self.archive = draft
    }

    private func change(_ edit: (inout Archive) -> Void) {
        var draft = self.archive
        edit(&draft)
        do { try self.save(draft) }
        catch { self.notice = SignError.file.localizedDescription }
    }

    private static func upsert(_ work: Work, in archive: inout Archive, activate: Bool = true) {
        var copy = work
        copy.modified = .now
        if let index = archive.works.firstIndex(where: { $0.id == copy.id }) { archive.works[index] = copy }
        else { archive.works.append(copy) }
        if !copy.unfinished { archive.progress.didCreate(copy.id) }
        if activate { archive.last = copy.id }
    }

    private func seed() {
        self.archive.firstLaunchSeen = true
        self.archive.pro = Launch.arguments.contains("-pro")
        guard Launch.value("-state") != "empty" else { return }
        var first = Work()
        var second = Work(text: "ピースして")
        second.event = "Live"
        if Launch.value("-state") == "draft" { first.text = ""; first.cursor = 0 }
        if Launch.value("-state") == "overflow" { first.style.heightMM = 170 }
        if Launch.value("-state") == "paper" { first.paper = .a4 }
        if Launch.value("-state") == "size" { first.board.width = 0 }
        if let raw = Launch.value("-effect"), let effect = Effect(rawValue: raw) { first.style.effect = effect }
        if Launch.arguments.contains("-spent-outline") { self.archive.tastes = Self.usedOutline() }
        self.archive.works = [first, second]
        self.archive.last = first.id
        self.archive.stage = first
        self.archive.library = [.init(kind: .style, work: Work())]
    }

    private static func usedOutline() -> TasteLedger {
        var ledger = TasteLedger(), work = Work()
        work.style.outlines.append(.init(color: Swatch.white, mm: 2))
        try? ledger.commit(&work, pro: false)
        return ledger
    }
}

struct LocalFolders {
    let root: URL
    let exports: URL

    var archive: URL { self.root.appendingPathComponent("works.json") }
    var images: URL { self.root.appendingPathComponent("Images", isDirectory: true) }
    var fonts: URL { self.root.appendingPathComponent("Fonts", isDirectory: true) }

    static var live: Self {
        let home = URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
        return .init(root: home.appendingPathComponent("Library/Application Support/FanSign", isDirectory: true),
                     exports: home.appendingPathComponent("Documents/FanSign", isDirectory: true))
    }
    static var testing: Self {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("FanSign-" + UUID().uuidString, isDirectory: true)
        return .init(root: dir, exports: dir.appendingPathComponent("Exports", isDirectory: true))
    }

    func prepare() throws {
        for url in [self.root, self.images, self.fonts, self.exports] {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        }
    }

    func output(_ data: Data, ext: String, page: Int? = nil) throws -> URL {
        try self.prepare()
        let key = String(UUID().uuidString.prefix(9))
        let suffix = page.map { "-" + String($0) } ?? ""
        let url = self.exports.appendingPathComponent("FanSign-" + key + suffix + "." + ext)
        try data.write(to: url, options: .atomic)
        return url
    }
}

@MainActor
final class Purchases: ObservableObject {
    static let identifier = "com.hgsldswk.fansign.pro"
    @Published private(set) var product: Product?
    @Published private(set) var busy = false
    @Published var message: String?
    private var watcher: Task<Void, Never>?

    deinit { self.watcher?.cancel() }

    func listen(_ workspace: Workspace) {
        guard self.watcher == nil, !Launch.testing else { return }
        self.watcher = Task { [weak self, weak workspace] in
            for await verdict in StoreKit.Transaction.updates {
                guard !Task.isCancelled, let workspace else { return }
                if case .verified(let transaction) = verdict { await self?.update(transaction, workspace: workspace) }
            }
        }
        Task { [weak self] in await self?.entitlements(workspace, clearMissing: false) }
    }

    func load() async {
        guard !Launch.testing, !self.busy, self.product == nil else { return }
        self.busy = true
        defer { self.busy = false }
        do { self.product = try await Product.products(for: [Self.identifier]).first { $0.type == .nonConsumable } }
        catch { self.message = "purchase.unavailable".localized }
        if self.product == nil { self.message = "purchase.unavailable".localized }
    }

    func buy(_ workspace: Workspace) async {
        if self.product == nil { await self.load() }
        guard !self.busy, let product = self.product else { return }
        self.busy = true; self.message = nil
        defer { self.busy = false }
        do {
            switch try await product.purchase() {
            case .success(.verified(let transaction)): await self.update(transaction, workspace: workspace)
            case .pending: self.message = "purchase.pending".localized
            case .userCancelled: break
            default: self.message = "purchase.unavailable".localized
            }
        } catch { self.message = "purchase.unavailable".localized }
    }

    func restore(_ workspace: Workspace) async {
        guard !self.busy, !Launch.testing else { return }
        self.busy = true; self.message = nil
        defer { self.busy = false }
        do {
            try await AppStore.sync()
            await self.entitlements(workspace, clearMissing: true)
            self.message = (workspace.archive.pro ? "purchase.restored" : "purchase.none").localized
        } catch { self.message = "purchase.unavailable".localized }
    }

    private func entitlements(_ workspace: Workspace, clearMissing: Bool) async {
        for await verdict in StoreKit.Transaction.currentEntitlements {
            guard case .verified(let transaction) = verdict,
                  transaction.productID == Self.identifier, transaction.productType == .nonConsumable else { continue }
            await self.update(transaction, workspace: workspace)
            return
        }
        if clearMissing { workspace.setPro(false) }
    }

    private func update(_ transaction: StoreKit.Transaction, workspace: Workspace) async {
        guard transaction.productID == Self.identifier, transaction.productType == .nonConsumable else { return }
        let active = transaction.revocationDate == nil && !transaction.isUpgraded
        workspace.setPro(active)
        if active { workspace.paywall = false }
        await transaction.finish()
    }
}
