import Foundation
import PDFKit
import XCTest
@testable import FanSign

final class FanSignTests: XCTestCase {
    func testStrokeRadiiAreCumulativeAndMillimetersConvertToPoints() {
        let outlines = [Outline(color: 0, mm: 1.2), Outline(color: 1, mm: 2.5), Outline(color: 2, mm: 3)]
        let radii = Outline.radii(outlines)
        XCTAssertEqual(radii[0], 1.2, accuracy: 0.0001)
        XCTAssertEqual(radii[2], 6.7, accuracy: 0.0001)
        XCTAssertEqual(25.4 * Physical.pointsPerMM, 72, accuracy: 0.0001)
        XCTAssertEqual(Physical.pixels(297), 3508)
        XCTAssertEqual(Physical.pixels(89), 1051)
    }

    func testVerticalPunctuationUsesVerticalFormsAndLatinRotates() {
        XCTAssertEqual(Lettering.verticalGlyph("「").text, "﹁")
        XCTAssertEqual(Lettering.verticalGlyph("」").text, "﹂")
        XCTAssertEqual(Lettering.verticalGlyph("ー").text, "｜")
        XCTAssertEqual(Lettering.verticalGlyph("。").text, "︒")
        XCTAssertEqual(Lettering.verticalGlyph("…").text, "︙")
        XCTAssertEqual(Lettering.verticalGlyph("A").rotation, -.pi / 2, accuracy: 0.0001)
        XCTAssertEqual(Lettering.verticalGlyph("応").rotation, 0)
        var work = Work(text: "「応援ー。」")
        work.style.layout = .vertical
        let proof = Lettering.paths(for: work)
        XCTAssertEqual(proof.glyphs.count, 6)
        XCTAssertGreaterThan(proof.bounds.height, proof.bounds.width)
    }

    func testLayoutFitKeepsOutlinesInsideFaceAndAppliesOnlyLayoutAndHeight() throws {
        var work = Work(text: "指さして")
        work.stickers = [Sticker()]
        work.style.heightMM = 170
        work.style.outlines[1].mm = 9
        work.style.rotation = 8
        let choices = LayoutFit.choices(for: work)
        XCTAssertEqual(choices.map(\.layout), [.horizontal, .two, .vertical])
        let safe = SignArtwork.boardPath(work.board, inset: 7)
        for choice in choices {
            var result = choice.applying(to: work)
            XCTAssertTrue(LayoutFit.contains(Lettering.paths(for: result), in: safe, rounded: true))
            XCTAssertLessThan(result.style.heightMM, 350)
            result.style.heightMM += 0.5
            XCTAssertFalse(LayoutFit.contains(Lettering.paths(for: result), in: safe, rounded: true))
            result.style.layout = work.style.layout
            result.style.heightMM = work.style.heightMM
            XCTAssertEqual(result, work)
        }
        let vertical = try XCTUnwrap(choices.first { $0.layout == .vertical })
        let fitted = vertical.applying(to: work)
        let pdf = try XCTUnwrap(PDFDocument(data: Output.makePDF(work: fitted)))
        XCTAssertEqual(pdf.pageCount, 1)
    }

    func testLayoutFitHonorsManualBreaksAndUnavailableFaces() {
        var work = Work(text: "応援\n하트")
        work.board = Board(width: 260, height: 200, shape: .rectangle)
        let choices = LayoutFit.choices(for: work)
        XCTAssertEqual(choices.map(\.layout), [.horizontal, .vertical])
        XCTAssertTrue(choices.allSatisfy { $0.applying(to: work).text == work.text })
        work.board = Board(width: 15, height: 15, shape: .fan)
        XCTAssertTrue(LayoutFit.choices(for: work).isEmpty)
        work.board = Board()
        work.style.hidden = true
        XCTAssertTrue(LayoutFit.choices(for: work).isEmpty)
    }

    func testPageCountAndAlignmentUseFixedOverlap() throws {
        var work = Work()
        work.paper = .tileA4
        work.landscapePaper = false
        let plan = PagePlan(work: work)
        XCTAssertEqual(plan.tiles.count, 2)
        XCTAssertEqual(plan.columns, 2)
        XCTAssertEqual(plan.rows, 1)
        XCTAssertEqual(plan.tiles[0].window.intersection(plan.tiles[1].window).width, 10, accuracy: 0.0001)
        XCTAssertEqual(plan.tiles[0].markers.count, 2)
        XCTAssertEqual(plan.tiles[1].markers.count, 2)
        for index in 0..<2 {
            let tile = plan.tiles[index]
            XCTAssertEqual(tile.number, index + 1)
            XCTAssertTrue(tile.markers.allSatisfy { !plan.safe.contains($0) })
        }
        XCTAssertEqual(plan.tiles[0].markers[0].x - plan.tiles[0].origin.x,
                       plan.tiles[1].markers[0].x - plan.tiles[1].origin.x, accuracy: 0.0001)
    }

    func testAllPDFMediaBoxesHaveExactPaperDimensions() throws {
        for paper in Paper.allCases {
            var work = Work(text: "♡")
            work.style.heightMM = 15
            work.board = Board(width: 45, height: 45, shape: .rectangle)
            work.paper = paper
            let pdf = try XCTUnwrap(PDFDocument(data: Output.makePDF(work: work)))
            XCTAssertEqual(pdf.pageCount, 1, paper.rawValue)
            let page = try XCTUnwrap(pdf.page(at: 0)).bounds(for: .mediaBox)
            XCTAssertEqual(page.width / Physical.pointsPerMM, paper.size.width, accuracy: 0.01, paper.rawValue)
            XCTAssertEqual(page.height / Physical.pointsPerMM, paper.size.height, accuracy: 0.01, paper.rawValue)
        }
    }

    func testRhinestonesRingTheOutlineAndSurviveStyleCode() throws {
        let square = CGPath(rect: CGRect(x: 0, y: 0, width: 10, height: 10), transform: nil)
        let tight = SignArtwork.rhinestoneCenters(around: square, offset: 0)
        XCTAssertEqual(tight.count, 15, accuracy: 1)
        for p in tight {
            let onEdge: Bool = min(abs(p.x), abs(p.x - 10), abs(p.y), abs(p.y - 10)) < 0.001
            XCTAssertTrue(onEdge)
        }
        let ring = SignArtwork.rhinestoneCenters(around: square, offset: 1.3)
        XCTAssertGreaterThan(ring.count, tight.count)
        let inner = CGRect(x: 0.5, y: 0.5, width: 9, height: 9)
        XCTAssertFalse(ring.contains(where: { inner.contains($0) }))
        var work = Work(); work.style.effect = .rhinestone
        let code = try XCTUnwrap(StyleCode.encode(SharedWork(kind: .template, work: work)))
        XCTAssertEqual(try StyleCode.decode(code).work.style.effect, .rhinestone)
        XCTAssertEqual(Effect.allCases.firstIndex(of: .shadow), 12)
    }

    func testCodeIntegrityAndBounds() throws {
        let original = SharedWork(kind: .template, work: Work())
        let code = try XCTUnwrap(StyleCode.encode(original))
        XCTAssertTrue(code.hasPrefix("FS1:"))
        XCTAssertLessThanOrEqual(code.count, 300)
        let imported = try StyleCode.decode(code)
        XCTAssertEqual(imported.kind, original.kind)
        XCTAssertEqual(imported.work.style, original.work.style)
        XCTAssertEqual(imported.work.text, original.work.text)
        let corrupt = String(code.prefix(14)) + (code.dropFirst(14).first == "A" ? "B" : "A") + String(code.dropFirst(15))
        XCTAssertThrowsError(try StyleCode.decode(corrupt))
        XCTAssertThrowsError(try StyleCode.decode("FS2:" + String(code.dropFirst(4))))
        XCTAssertThrowsError(try StyleCode.decode("FS1:" + String(repeating: "A", count: 297)))
        XCTAssertThrowsError(try StyleCode.decode("FS1:%"))
        var oversized = original
        oversized.work.board.width = 1201
        XCTAssertThrowsError(try SharedWork.read(oversized.data()))
        oversized.work.board.width = 100
        oversized.work.style.outlines[0].mm = 99
        XCTAssertNil(StyleCode.encode(oversized))
    }

    @MainActor
    func testPackageImportDeduplicatesWithoutChangingDraftOrTaste() throws {
        let folders = LocalFolders.testing
        defer { try? FileManager.default.removeItem(at: folders.root) }
        let workspace = Workspace(folders: folders)
        let draft = workspace.start("ピースして")
        var source = Work(text: "こっち見て")
        source.style.effect = .puff
        let first = try SharedWork.read(SharedWork(kind: .template, work: source).data())
        let result = try workspace.importItem(first)
        XCTAssertTrue(result.inserted)
        source.id = UUID()
        source.modified = .distantPast
        let second = try SharedWork.read(SharedWork(kind: .template, work: source).data())
        let repeated = try workspace.importItem(second)
        XCTAssertEqual(result.entry.id, repeated.entry.id)
        XCTAssertFalse(repeated.inserted)
        XCTAssertEqual(workspace.archive.library.count, 1)
        XCTAssertEqual(workspace.latest?.id, draft.id)
        XCTAssertTrue(workspace.archive.tastes.spent.isEmpty)
        XCTAssertTrue(result.entry.work.approved(.puff))
    }

    @MainActor
    func testTasteOnlyDebitsAfterPersistedResultAndBlocksFurtherAdvancedEdits() throws {
        let folders = LocalFolders.testing
        defer { try? FileManager.default.removeItem(at: folders.root) }
        let workspace = Workspace(folders: folders)
        var draft = workspace.start("指さして")
        draft.style.outlines.append(.init(color: Swatch.white, mm: 1.1))
        XCTAssertTrue(workspace.canApply(draft))
        workspace.autosave(draft)
        XCTAssertTrue(workspace.archive.tastes.spent.isEmpty)
        let failed = Workspace(folders: .init(root: folders.archive, exports: folders.exports))
        XCTAssertThrowsError(try failed.persistResult(draft))
        XCTAssertTrue(failed.archive.tastes.spent.isEmpty)
        let approved = try workspace.persistResult(draft)
        XCTAssertEqual(workspace.archive.tastes.spent, [.outlines])
        XCTAssertTrue(workspace.canApply(approved))
        let reopened = Workspace(folders: folders)
        XCTAssertEqual(reopened.archive.tastes.spent, [.outlines])
        var edited = approved
        edited.style.outlines[2].mm = 2
        XCTAssertFalse(workspace.canApply(edited))
        XCTAssertTrue(workspace.paywall)
        XCTAssertEqual(workspace.premiumReason, .outlines)
        edited.style.outlines.removeLast()
        XCTAssertTrue(workspace.canApply(edited))
        _ = try workspace.persistResult(approved)
        XCTAssertEqual(workspace.archive.tastes.spent, [.outlines])
    }

    func testMilestonesAndRatingOnlyFireAtTheirThresholds() {
        var progress = Progress()
        let first = UUID()
        for _ in 0..<20 { progress.didCreate(first) }
        XCTAssertTrue(progress.pending.isEmpty)
        for _ in 0..<9 { progress.didCreate(UUID()) }
        XCTAssertEqual(progress.pending, [.ten])
        progress.didExport(pdf: true)
        progress.didExport(pdf: true)
        XCTAssertFalse(progress.requestRating(version: "1.0"))
        progress.didExport(pdf: false)
        XCTAssertTrue(progress.requestRating(version: "1.0"))
        XCTAssertFalse(progress.requestRating(version: "1.0"))
        XCTAssertEqual(progress.pending, [.ten, .firstPrint])
    }

    func testJapanesePhraseBookHasTwelveGroupsAndRenders() {
        XCTAssertEqual(PhraseBook.groups.count, 12)
        XCTAssertTrue(PhraseBook.groups.allSatisfy { $0.count == 12 })
        XCTAssertEqual(Set(PhraseBook.groups.flatMap { $0 }).count, 144)
        for text in PhraseBook.groups.flatMap({ $0 }) {
            let paths = Lettering.paths(for: Work(text: text))
            XCTAssertFalse(paths.glyphs.isEmpty, text)
        }
    }
}
