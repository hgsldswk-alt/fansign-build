import PhotosUI
import StoreKit
import SwiftUI
import UniformTypeIdentifiers

@main
struct FanSignApp: App {
    @UIApplicationDelegateAdaptor(SignAppDelegate.self) private var delegate
    var body: some Scene { WindowGroup { SignRoot().preferredColorScheme(.light) } }
}

@MainActor
final class SignAppDelegate: NSObject, UIApplicationDelegate {
    static var orientations: UIInterfaceOrientationMask = .portrait
    func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        Self.orientations
    }

    static func rotate(_ mode: UIInterfaceOrientationMask) {
        Self.orientations = mode
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        for scene in scenes where scene.activationState == .foregroundActive {
            scene.windows.first(where: \.isKeyWindow)?.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
            scene.requestGeometryUpdate(.iOS(interfaceOrientations: mode))
        }
    }
}

enum Route: String, Identifiable {
    case home, edit, print, works, library, settings, phrases, distance, share, exchange, adjust
    var id: Self { self }
}

@MainActor
struct SignRoot: View {
    @StateObject private var workspace = Workspace()
    @StateObject private var purchases = Purchases()
    @State private var route = Route.home
    @State private var history: [Route] = []
    @State private var initialized = false
    @State private var work = Work()
    @State private var undo: [Work] = []
    @State private var redo: [Work] = []
    @State private var stage: Work?
    @State private var shareKind = LibraryKind.template
    @State private var shareSource = Work()
    @State private var shareMilestone: Milestone?
    @State private var importPreview: SharedWork?
    @State private var choosingStage = false
    @State private var showWorkPicker = false
    @State private var reviewTask: Task<Void, Never>?
    @Environment(\.requestReview) private var requestReview
    @Environment(\.scenePhase) private var scene

    var body: some View {
        Group {
            if let stage = self.stage {
                StageView(work: stage, images: self.workspace.artwork(stage), change: self.workspace.updateStage, close: {
                    self.stage = nil
                    self.quietHome()
                })
            } else {
                self.main
                    .background(warm.ignoresSafeArea())
                    .safeAreaInset(edge: .bottom, spacing: 3) { self.bottom }
            }
        }
        .tint(rose)
        .environmentObject(self.workspace)
        .environmentObject(self.purchases)
        .sheet(isPresented: self.$workspace.paywall, onDismiss: {
            self.workspace.premiumReason = nil
            self.quietHome()
        }) {
            Paywall().environmentObject(self.workspace).environmentObject(self.purchases)
        }
        .sheet(isPresented: self.$showWorkPicker) {
            self.stagePicker.environmentObject(self.workspace).environmentObject(self.purchases)
        }
        .onOpenURL { self.openIncoming($0) }
        .task {
            guard !self.initialized else { return }
            self.initialized = true
            self.purchases.listen(self.workspace)
            self.workspace.firstLaunch()
            self.initialRoute()
            self.quietHome()
        }
        .onChange(of: self.route) { _, _ in self.quietHome() }
        .onChange(of: self.scene) { _, _ in self.quietHome() }
        .onDisappear { self.reviewTask?.cancel() }
    }

    private var main: some View {
        VStack(spacing: 0) {
            if let message = self.workspace.notice {
                HStack {
                    Text(message).font(.footnote.weight(.semibold)).accessibilityIdentifier("notice-message")
                    Spacer()
                    ToolButton(icon: "xmark", key: "action.close", id: "close-notice") { self.workspace.notice = nil }
                }
                .padding(.horizontal, 15).background(gold.opacity(0.28))
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("notice")
            }
            self.content
        }
    }

    @ViewBuilder private var content: some View {
        switch self.route {
        case .home:
            HomeView(recent: self.workspace.latest, open: { self.open($0, route: .edit) },
                     shareBadge: { badge in
                         self.shareMilestone = badge
                         self.share(.template, self.workspace.latest ?? Work())
                     },
                     phrase: { self.openPhrase($0) }, printNow: { self.printNow() }, stageNow: { self.stageNow() },
                     navigate: self.go, milestone: self.$shareMilestone)
        case .edit:
            EditorView(work: self.draft, close: self.back, adjust: { self.go(.adjust) }, printNow: { self.go(.print) },
                       library: { self.go(.library) }, undo: self.undoEdit, redo: self.redoEdit)
        case .adjust:
            AdjustView(work: self.draft, close: self.back)
        case .print:
            PrintView(work: self.draft, close: self.back, stage: { self.stageNow(self.work) },
                      share: { self.share(.template, self.work) }, adjust: { self.go(.adjust) })
        case .works:
            WorksView(close: self.back, open: { self.open($0, route: .edit) },
                      share: { self.share(.template, $0) }, exchange: { self.go(.exchange) })
        case .library:
            let applying = self.history.contains(.edit)
            LibraryView(work: applying ? self.draft : nil, close: self.back,
                        share: { self.share($0.kind, $0.work) }, exchange: { self.go(.exchange) },
                        apply: { entry in
                            if applying {
                                let updated = self.workspace.apply(entry, to: self.work)
                                self.draft.wrappedValue = updated
                                if self.work == updated, entry.kind == .palette,
                                   self.workspace.archive.importIndex.values.contains(entry.id) {
                                    self.workspace.notice = "library.appliedImportedPalette".localized
                                }
                                self.back()
                            } else {
                                let new = self.workspace.apply(entry, to: Work())
                                self.workspace.autosave(new)
                                self.open(new, route: .edit)
                            }
                        })
        case .settings: SettingsView(close: self.back, exchange: { self.go(.exchange) })
        case .phrases:
            PhrasesView(close: self.back, use: { value in
                if self.choosingStage { self.choosingStage = false; self.stageNow(Work(text: value)) }
                else { self.openPhrase(value) }
            })
        case .distance:
            DistanceView(work: self.work, close: self.back, stage: { self.stageNow(self.work) },
                         shorten: { self.back(); self.go(.adjust) }, twoLines: {
                             var work = self.work
                             work.style.layout = .two
                             self.draft.wrappedValue = work
                         })
        case .share:
            ShareView(source: self.shareSource, kind: self.shareKind, headline: self.shareMilestone,
                      close: { self.shareMilestone = nil; self.back() })
        case .exchange:
            ImportView(preview: self.$importPreview, close: { self.importPreview = nil; self.back() })
        }
    }

    @ViewBuilder private var bottom: some View {
        switch self.route {
        case .home, .works, .library where !self.history.contains(.edit):
            VStack(spacing: 5) {
                if self.route == .home {
                    SignAction(key: "home.new", id: "new-work", icon: "plus") {
                        self.open(self.workspace.start(""), route: .edit)
                    }
                }
                HStack(spacing: 0) {
                    self.tab(.home, icon: "house.fill", key: "home.tab")
                    self.tab(.works, icon: "square.stack", key: "home.works")
                    self.tab(.library, icon: "square.grid.2x2", key: "home.library")
                }
                .overlay(alignment: .top) { Divider() }
            }.padding(.horizontal, 14).padding(.top, 4).background(warm)
        case .edit:
            HStack(spacing: 8) {
                SignAction(key: "stage.distance", id: "editor-distance", tone: .dark) { self.go(.distance) }
                SignAction(key: "print.title", id: "editor-print") { self.go(.print) }
            }.padding(.horizontal, 14).padding(.vertical, 3).background(warm)
        default: EmptyView()
        }
    }

    private func tab(_ destination: Route, icon: String, key: String) -> some View {
        Button {
            self.history = []
            self.route = destination
        } label: {
            VStack(spacing: 3) {
                Image(systemName: icon).font(.system(size: 16, weight: .bold))
                Text(key.localized).font(.caption2.weight(.bold)).lineLimit(1).minimumScaleFactor(0.6)
            }
            .foregroundStyle(self.route == destination ? berry : .secondary)
            .frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityIdentifier("tab-" + destination.rawValue)
    }

    private var stagePicker: some View {
        VStack(spacing: 14) {
            ScreenHeader(title: "stage.title") { self.showWorkPicker = false }
            CardRow(title: PhraseBook.featured[0], icon: "star.fill", color: gold)
            SignAction(key: "action.use", id: "stage-default") {
                self.showWorkPicker = false
                self.stageNow(Work(), pickIfEmpty: false)
            }
            SignAction(key: "home.phrases", id: "stage-phrases", tone: .soft) {
                self.showWorkPicker = false
                self.choosingStage = true
                self.go(.phrases)
            }
        }.padding().presentationDetents([.medium])
    }

    private var draft: Binding<Work> {
        Binding(get: { self.work }, set: { candidate in self.update(candidate) })
    }

    private func update(_ candidate: Work) {
        guard candidate != self.work, self.workspace.canApply(candidate) else { return }
        self.undo.append(self.work)
        if self.undo.count > 60 { self.undo.removeFirst() }
        self.redo = []
        self.work = candidate
        self.workspace.autosave(candidate)
    }

    private func undoEdit() {
        guard let previous = self.undo.popLast() else { return }
        self.redo.append(self.work)
        self.work = previous
        self.workspace.autosave(previous)
    }

    private func redoEdit() {
        guard let next = self.redo.last, self.workspace.canApply(next) else { return }
        self.redo.removeLast()
        self.undo.append(self.work)
        self.work = next
        self.workspace.autosave(next)
    }

    private func go(_ next: Route) {
        guard self.route != next else { return }
        self.history.append(self.route)
        self.route = next
    }

    private func back() {
        self.route = self.history.popLast() ?? .home
    }

    private func open(_ work: Work, route: Route) {
        self.work = work
        self.undo = []; self.redo = []
        self.go(route)
    }

    private func openPhrase(_ value: String) { self.open(self.workspace.start(value), route: .edit) }

    private func printNow() {
        self.open(self.workspace.latest ?? self.workspace.start(PhraseBook.featured[0]), route: .print)
    }

    private func stageNow(_ selection: Work? = nil, pickIfEmpty: Bool = true) {
        guard let value = selection ?? self.workspace.archive.stage ?? self.workspace.latest,
              !value.unfinished else {
            if pickIfEmpty { self.showWorkPicker = true }
            return
        }
        guard self.workspace.canApply(value) else { return }
        self.stage = value
        self.workspace.updateStage(value)
    }

    private func share(_ kind: LibraryKind, _ value: Work) {
        self.shareKind = kind; self.shareSource = value
        self.go(.share)
    }

    private func openIncoming(_ url: URL) {
        guard url.pathExtension.lowercased() == "fansign" else { return }
        do {
            self.importPreview = try PlatformFiles.openPackage(url)
            self.go(.exchange)
        } catch { self.workspace.notice = error.localizedDescription }
    }

    private func initialRoute() {
        guard Launch.testing else { return }
        if let value = Launch.value("-screen"), let screen = Route(rawValue: value) {
            self.work = self.workspace.latest ?? Work()
            if screen == .share { self.shareSource = self.work }
            self.route = screen
        } else if let state = Launch.value("-state") {
            self.work = self.workspace.latest ?? Work()
            switch state {
            case "ready", "overflow": self.route = .edit
            case "paper", "done", "photos", "size": self.route = .print
            default: break
            }
        }
    }

    private func quietHome() {
        self.reviewTask?.cancel()
        guard !Launch.testing, self.route == .home, self.stage == nil, self.scene == .active, !self.workspace.paywall,
              !self.showWorkPicker, self.workspace.notice == nil else { return }
        self.reviewTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(900))
            guard !Task.isCancelled, self.route == .home, self.stage == nil, self.scene == .active,
                  !self.workspace.paywall, !self.showWorkPicker, self.workspace.notice == nil else { return }
            if self.shareMilestone == nil { self.shareMilestone = self.workspace.takeMilestone() }
            if self.shareMilestone == nil, self.workspace.canRequestRating() { self.requestReview() }
        }
    }
}

struct HomeView: View {
    @EnvironmentObject private var workspace: Workspace
    let recent: Work?
    let open: (Work) -> Void
    let shareBadge: (Milestone) -> Void
    let phrase: (String) -> Void
    let printNow: () -> Void
    let stageNow: () -> Void
    let navigate: (Route) -> Void
    @Binding var milestone: Milestone?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("app.title".localized).font(.system(size: 29, weight: .black))
                        Text("home.subtitle".localized).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    ToolButton(icon: "gearshape.fill", key: "settings.title", id: "home-settings") { self.navigate(.settings) }
                }
                self.hero
                HStack(spacing: 8) {
                    self.quick("home.print", icon: "printer.fill", color: gold, id: "home-print", self.printNow)
                    self.quick("home.stage", icon: "arrow.up.left.and.arrow.down.right", color: cyan, id: "home-stage", self.stageNow)
                }
                HStack {
                    Text("home.phrases".localized).font(.headline)
                    Spacer()
                    PillButton(title: "home.count".localized, id: "all-phrases") { self.navigate(.phrases) }
                }
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 7), GridItem(.flexible(), spacing: 7)], spacing: 7) {
                    ForEach(Array(PhraseBook.featured.enumerated()), id: \.offset) { i, text in
                        PhraseButton(text: text, index: i, id: "phrase-" + String(i)) { self.phrase(text) }
                    }
                }
                if let work = self.workspace.archive.works.first(where: { $0.id != self.recent?.id }) ?? self.recent {
                    HStack {
                        Text("home.works".localized).font(.headline)
                        Spacer()
                        Text(self.workspace.archive.works.count.formatted()).font(.caption).foregroundStyle(.secondary)
                    }
                    Button { self.open(work) } label: {
                        CardRow(title: work.name, detail: work.paper.label + " · " + self.dimensions(work),
                                icon: "sparkle", color: cyan, pill: "home.draft".localized)
                    }.buttonStyle(.plain).accessibilityIdentifier("home-work-row")
                }
                if let milestone = self.milestone {
                    CardRow(title: ("milestone." + milestone.rawValue).localized, icon: "rosette", color: gold)
                    HStack {
                        SignAction(key: "share.image", id: "home-milestone-share", icon: "square.and.arrow.up", tone: .soft) {
                            self.shareBadge(milestone)
                        }
                        ToolButton(icon: "xmark", key: "action.close", id: "home-milestone-dismiss") { self.milestone = nil }
                    }
                }
            }.padding(.horizontal, 14).padding(.bottom, 8)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("home-screen")
    }

    private var hero: some View {
        let draft = self.recent?.unfinished == true
        let light = self.recent == nil || draft
        return VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text((self.recent == nil ? "state.empty" : self.recent!.unfinished ? "state.draft" : "home.latest").localized)
                    .font(.headline.weight(.black))
                Spacer()
                if draft { MarkerIcon(name: "pencil", color: cyan) }
                else if self.recent != nil { Pill(title: "status.saved".localized, dark: true) }
            }
            ZStack {
                Image("UchiwaHero").resizable().scaledToFit().accessibilityHidden(true)
                if let recent, !recent.unfinished {
                    SignPreview(work: recent, images: self.workspace.artwork(recent), face: false, fraction: 0.98)
                        .frame(width: 126, height: 131).offset(y: -15)
                }
            }.frame(maxWidth: .infinity).frame(height: 188)
            HStack {
                Text(self.recent.map { self.dimensions($0) } ?? "home.new".localized)
                    .font(.caption.weight(.semibold))
                Spacer()
                Image(systemName: "arrow.up.right").font(.system(size: 18, weight: .heavy)).foregroundStyle(.white)
                    .frame(width: 40, height: 40)
                    .background(rose, in: RoundedRectangle(cornerRadius: 12))
            }
        }
        .padding(12).foregroundStyle(light ? ink : .white)
        .background(light ? .white : ink, in: RoundedRectangle(cornerRadius: 18))
        .shadow(color: ink.opacity(light ? 0.07 : 0), radius: 10, x: 0, y: 4)
        .contentShape(RoundedRectangle(cornerRadius: 18))
        .onTapGesture {
            self.open(self.recent ?? self.workspace.start(""))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel((self.recent == nil ? "state.empty" : self.recent!.unfinished ? "state.draft" : "home.latest").localized)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { self.open(self.recent ?? self.workspace.start("")) }
        .accessibilityIdentifier(self.recent == nil ? "state-empty" : self.recent!.unfinished ? "state-draft" : "resume-work")
    }

    private func quick(_ key: String, icon: String, color: Color, id: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                MarkerIcon(name: icon, color: color)
                Text(key.localized).font(.subheadline.weight(.heavy)).lineLimit(1).minimumScaleFactor(0.7)
                Spacer(minLength: 0)
            }.padding(8).signCard()
        }.buttonStyle(.plain).accessibilityIdentifier(id)
    }

    private func dimensions(_ work: Work) -> String { "\(work.board.width.formatted()) × \(work.board.height.formatted()) mm" }
}

struct PhraseButton: View {
    let text: String
    let index: Int
    let id: String
    let action: () -> Void
    var body: some View {
        Button(action: self.action) {
            HStack(spacing: 7) {
                Image(systemName: ["hand.point.up.left.fill", "sparkle", "heart", "hand.wave.fill"][self.index % 4])
                    .font(.system(size: 16, weight: .heavy))
                Text(self.text).font(.subheadline.weight(.heavy)).lineLimit(1).minimumScaleFactor(0.7)
                Spacer(minLength: 0)
            }.foregroundStyle(ink).padding(.horizontal, 8).frame(minHeight: 44)
                .background([blush, gold.opacity(0.24), cyan.opacity(0.24), blush][self.index % 4],
                            in: RoundedRectangle(cornerRadius: 12)).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityIdentifier(self.id)
    }
}

struct PhrasesView: View {
    let close: () -> Void
    let use: (String) -> Void
    @State private var search = ""
    var body: some View {
        VStack(spacing: 8) {
            ScreenHeader(title: "home.phrases", close: self.close).padding(.horizontal, 14)
            TextField("action.search".localized, text: self.$search)
                .textFieldStyle(.roundedBorder).padding(.horizontal, 14).accessibilityIdentifier("phrases-search")
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 13) {
                    ForEach(Array(PhraseBook.groups.enumerated()), id: \.offset) { group, items in
                        let filtered = items.filter { self.search.isEmpty || $0.localizedCaseInsensitiveContains(self.search) }
                        if !filtered.isEmpty {
                            Text(("group." + String(group)).localized).font(.headline)
                            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 6) {
                                ForEach(Array(filtered.enumerated()), id: \.offset) { entry, value in
                                    PhraseButton(text: value, index: entry, id: "template-\(group)-\(entry)") { self.use(value) }
                                }
                            }
                        }
                    }
                }.padding(14)
            }
        }
    }
}
