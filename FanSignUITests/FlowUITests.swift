import UIKit
import XCTest

final class FlowUITests: XCTestCase {
    private static let storeLanguages = ["ja", "en", "zh-Hans", "zh-Hant"]
    private static let paletteCode = "FS1:G6mPMzF8MnwwfDB8SGlyYWdpbm9TYW5zLVc4fDNjYzhjOHxmNWMzNDJ8NjUuMDAsMS4wMCwwLjAwLDkwLjAwLDAuMDAsMC4wMCwwLjAwfGZmZmZmZjoyLjAsZjVjMzQyOjQuMHwwfDEyMTIxMnwyOTUuMHwyODUuMHxHTyBURUFN"

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
        executionTimeAllowance = 900
    }

    func testFreeFlowAndOutlinePaywall() {
        let app = self.launch(args: ["-spent-outline"])
        self.click("phrase-0", in: app)
        self.click("outline-1", in: app, scroll: "editor-scroll")
        self.click("outline-2", in: app, scroll: "editor-scroll")
        self.click("editor-print", in: app)
        self.click("save-pdf", in: app, scroll: "print-scroll")
        self.find("state-done", in: app, scroll: "print-scroll", timeout: 35)
        self.click("print-stage", in: app, scroll: "print-scroll")
        self.find("stage-screen", in: app)
        self.click("close-stage", in: app)
        self.find("print-screen", in: app)
        self.click("back", in: app)
        self.click("outline-3", in: app, scroll: "editor-scroll")
        self.find("paywall-screen", in: app)
        self.find("tier-reason", in: app)
        self.click("dismiss-paywall", in: app)
        self.find("editor-screen", in: app)
    }

    func testReviewDemo() {
        let app = self.launch(language: "ja", args: ["-state", "empty", "-paywall"])
        self.find("paywall-screen", in: app)
        sleep(2)
        self.click("dismiss-paywall", in: app)
        self.find("home-screen", in: app)
        sleep(2)

        self.click("phrase-0", in: app)
        self.find("editor-screen", in: app)
        let originalText = self.find("editor-text", in: app).label
        self.click("outline-1", in: app, scroll: "editor-scroll")
        sleep(2)
        self.click("outline-2", in: app, scroll: "editor-scroll")
        sleep(2)

        self.click("editor-library", in: app, scroll: "editor-scroll")
        self.find("library-screen", in: app)
        self.click("library-import", in: app)
        let input = self.find("input-style-code", in: app, tappable: true)
        input.tap()
        input.typeText(Self.paletteCode)
        self.click("preview-code", in: app)
        self.find("incoming-preview", in: app)
        sleep(2)
        self.click("import-confirm", in: app)
        self.find("import-result", in: app)
        sleep(2)
        self.click("back", in: app)

        self.find("library-screen", in: app)
        let importedPalette = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "library-use-")).firstMatch
        XCTAssertTrue(importedPalette.waitForExistence(timeout: 12))
        XCTAssertTrue(importedPalette.isHittable)
        importedPalette.tap()
        self.find("editor-screen", in: app)
        XCTAssertEqual(self.find("editor-text", in: app).label, originalText)
        XCTAssertTrue(self.find("fill-3983560", in: app).isSelected)
        self.find("notice-message", in: app)
        sleep(2)

        self.click("editor-print", in: app)
        self.find("print-screen", in: app)
        self.click("paper-tileA4", in: app, scroll: "print-scroll")
        self.click("print-color", in: app, scroll: "print-scroll")
        self.find("color-safe", in: app, scroll: "print-scroll", tappable: true)
        sleep(2)
        self.click("color-safe", in: app, scroll: "print-scroll")
        sleep(2)
        self.click("test-strip", in: app, scroll: "print-scroll")
        self.find("state-done", in: app, scroll: "print-scroll", timeout: 35)
        sleep(2)

        self.click("back", in: app)
        self.find("editor-screen", in: app)
        self.click("editor-print", in: app)
        self.find("print-screen", in: app)
        XCTAssertTrue(self.find("paper-tileA4", in: app).isSelected)
        self.click("page-next", in: app, scroll: "print-scroll")
        sleep(2)
        self.click("save-pdf", in: app, scroll: "print-scroll")
        self.find("state-done", in: app, scroll: "print-scroll", timeout: 35)
        sleep(2)

        self.click("back", in: app)
        self.find("editor-screen", in: app)
        self.click("editor-distance", in: app)
        self.find("distance-screen", in: app)
        self.click("distance-15", in: app, scroll: "distance-scroll")
        sleep(2)
        self.click("distance-bright", in: app, scroll: "distance-scroll")
        self.find("distance-metrics", in: app, scroll: "distance-scroll")
        sleep(2)
        self.click("distance-stage", in: app, scroll: "distance-scroll")
        self.find("stage-screen", in: app)
        sleep(2)
        self.click("stage-canvas", in: app)
        self.find("close-stage-minimal", in: app, tappable: true)
        sleep(3)
        self.click("close-stage-minimal", in: app)
        self.find("distance-screen", in: app)
        self.click("close-stage", in: app)
        self.find("editor-screen", in: app)
        self.click("back", in: app)

        self.find("home-screen", in: app)
        self.click("home-settings", in: app)
        self.find("settings-screen", in: app)
        sleep(2)
        self.click("settings-purchase", in: app)
        let paywall = self.find("paywall-screen", in: app)
        self.find("purchase-buy", in: app, tappable: true)
        sleep(3)
        self.click("dismiss-paywall", in: app)
        self.find("settings-purchase", in: app, tappable: true)
        XCTAssertFalse(paywall.exists)
        sleep(2)
    }

    func testStateShots() {
        var app = self.launch(language: "en", args: ["-paywall"])
        self.find("paywall-screen", in: app)
        self.shot("paid-01-paywall", app: app)
        app.terminate()
        let states = ["empty", "draft", "ready", "overflow", "paper", "done", "photos", "size"]
        for (i, state) in states.enumerated() {
            app = self.launch(args: ["-state", state])
            let scroll = ["ready", "overflow"].contains(state) ? "editor-scroll" :
                ["paper", "done", "photos", "size"].contains(state) ? "print-scroll" : nil
            self.find("state-" + state, in: app, scroll: scroll, timeout: state == "done" ? 35 : 12)
            self.shot(String(format: "paid-%02d-state-%@", i + 2, state), app: app)
            app.terminate()
        }
    }

    func testStoreScreenshots() throws {
        let screens = [("home", "home-screen", "01-home"), ("edit", "editor-screen", "02-editor"),
                       ("print", "print-screen", "03-print"), ("distance", "distance-screen", "04-distance"),
                       ("share", "share-screen", "05-share")]
        for language in Self.storeLanguages {
            for (route, identifier, name) in screens {
                let app = self.launch(language: language, args: ["-screen", route])
                self.find(identifier, in: app)
                let shotName = "store-\(language)-\(name)"
                if route == "distance" {
                    let screenshot = try self.captureDistancePreview(in: app, language: language)
                    self.shot(shotName, screenshot: screenshot)
                } else {
                    self.shot(shotName, app: app)
                }
                app.terminate()
            }
        }
    }

    func testRhinestoneAndPuffEffectsRender() {
        for effect in ["rhinestone", "puff"] {
            let app = self.launch(args: ["-pro", "-screen", "edit", "-effect", effect])
            self.find("editor-screen", in: app)
            self.shot("paid-20-effect-" + effect, app: app)
            app.terminate()
        }
    }

    func testStoreColorProofScreenshots() {
        for language in Self.storeLanguages {
            let app = self.launch(language: language, args: ["-screen", "print"])
            self.find("print-screen", in: app)
            self.click("print-color", in: app, scroll: "print-scroll")
            self.find("test-strip", in: app, scroll: "print-scroll", tappable: true)
            let viewport = self.find("print-scroll", in: app).frame
            for id in ["print-color", "color-safe", "test-strip"] {
                let element = self.find(id, in: app)
                XCTAssertTrue(viewport.contains(element.frame), "\(language): \(id) must be visible in the same frame")
            }
            self.shot("store-\(language)-06-color-proof", app: app)
            app.terminate()
        }
    }

    func testStoreLibraryApplyScreenshots() {
        for language in Self.storeLanguages {
            let app = self.launch(language: language, args: ["-screen", "edit"])
            let originalText = self.find("editor-text", in: app).label
            XCTAssertTrue(originalText.contains("指さして"), language)
            let cyan = self.find("fill-3983560", in: app) // #3CC8C8
            XCTAssertFalse(cyan.isSelected, language)

            self.click("editor-library", in: app, scroll: "editor-scroll")
            self.click("library-import", in: app)
            let input = self.find("input-style-code", in: app, tappable: true)
            input.tap()
            input.typeText(Self.paletteCode)
            self.click("preview-code", in: app)
            self.find("incoming-preview", in: app)
            self.click("import-confirm", in: app)
            self.find("import-result", in: app)
            self.click("back", in: app)

            self.find("library-screen", in: app)
            let imported = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND label CONTAINS %@",
                                                           "library-use-", "GO TEAM")).firstMatch
            XCTAssertTrue(imported.waitForExistence(timeout: 12), language)
            XCTAssertTrue(imported.isHittable, language)
            imported.tap()

            self.find("editor-screen", in: app)
            let text = self.find("editor-text", in: app, tappable: true)
            XCTAssertEqual(text.label, originalText, language)
            XCTAssertTrue(cyan.isSelected, language)
            let notice = self.find("notice-message", in: app)
            XCTAssertTrue(app.frame.contains(notice.frame), language)
            XCTAssertTrue(self.find("editor-scroll", in: app).frame.contains(text.frame), language)
            self.shot("store-\(language)-07-library-apply", app: app)
            app.terminate()
        }
    }

    func testStoreLayoutFitScreenshots() {
        for language in Self.storeLanguages {
            let app = self.launch(language: language)
            self.click("phrase-0", in: app)
            let phrase = self.find("editor-text", in: app).label
            let before = self.find("editor-fit", in: app, tappable: true).value as? String
            XCTAssertNotNil(before, language)
            self.click("editor-fit", in: app)
            let horizontal = self.find("fit-option-horizontal", in: app, timeout: 25, tappable: true)
            let vertical = self.find("fit-option-vertical", in: app, tappable: true)
            let two = self.find("fit-option-two", in: app, tappable: true)
            vertical.tap()
            XCTAssertTrue(vertical.isSelected, language)
            two.tap()
            XCTAssertTrue(two.isSelected, language)
            XCTAssertFalse(vertical.isSelected, language)
            let selectedSize = two.value as? String
            XCTAssertNotNil(selectedSize, language)
            XCTAssertNotEqual(selectedSize, before, language)
            XCTAssertNotEqual(selectedSize, horizontal.value as? String, language)

            let safe = self.find("fit-scroll", in: app).frame
            let preview = self.find("fit-preview", in: app)
            XCTAssertTrue(!preview.label.isEmpty && (preview.label.hasPrefix(phrase) || phrase.hasPrefix(preview.label)),
                          "\(language): \(preview.label) / \(phrase)")
            for element in [preview, horizontal, two, vertical] {
                XCTAssertTrue(safe.contains(element.frame), language)
            }
            let apply = self.find("fit-apply", in: app, tappable: true)
            XCTAssertTrue(app.frame.contains(apply.frame), language)
            self.shot("store-\(language)-08-layout-fit", app: app)

            apply.tap()
            self.find("editor-screen", in: app)
            XCTAssertEqual(self.find("editor-text", in: app).label, phrase, language)
            XCTAssertEqual(self.find("editor-fit", in: app).value as? String, selectedSize, language)
            if language == "ja" {
                self.click("undo", in: app, scroll: "editor-scroll")
                XCTAssertEqual(self.find("editor-fit", in: app).value as? String, before)
                self.click("redo", in: app, scroll: "editor-scroll")
                self.click("editor-print", in: app)
                self.click("save-pdf", in: app, scroll: "print-scroll")
                self.find("state-done", in: app, scroll: "print-scroll", timeout: 35)
            }
            app.terminate()
        }
    }

    private func captureDistancePreview(in app: XCUIApplication, language: String) throws -> XCUIScreenshot {
        let nearest = self.find("distance-5", in: app, tappable: true)
        nearest.tap()
        XCTAssertTrue(nearest.isSelected, language)
        let bright = self.find("distance-bright", in: app, tappable: true)
        bright.tap()
        XCTAssertTrue(bright.isSelected, language)
        XCTAssertTrue(self.find("distance-paper", in: app).isSelected, language)

        let preview = self.find("distance-preview", in: app)
        XCTAssertEqual(preview.label, "指さして", language)
        let frame = preview.frame
        let screen = app.frame
        XCTAssertTrue(screen.contains(frame) && min(frame.width, frame.height) >= 140, language)

        let screenshot = app.screenshot()
        let image = try XCTUnwrap(screenshot.image.cgImage)
        let scale = CGAffineTransform(scaleX: CGFloat(image.width) / screen.width,
                                      y: CGFloat(image.height) / screen.height)
        let crop = frame.offsetBy(dx: -screen.minX, dy: -screen.minY).applying(scale).integral
        try self.verifyDistanceArtwork(try XCTUnwrap(image.cropping(to: crop)), language: language)
        return screenshot
    }

    private func verifyDistanceArtwork(_ image: CGImage, language: String) throws {
        let side = 64
        let bitmapInfo = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.noneSkipLast.rawValue
        let bitmap = try XCTUnwrap(CGContext(data: nil, width: side, height: side, bitsPerComponent: 8,
                                            bytesPerRow: side * 4, space: CGColorSpaceCreateDeviceRGB(),
                                            bitmapInfo: bitmapInfo))
        bitmap.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        let pixels = try XCTUnwrap(bitmap.data).assumingMemoryBound(to: UInt8.self)
        func rgb(_ x: Int, _ y: Int) -> (UInt8, UInt8, UInt8) {
            let offset = y * bitmap.bytesPerRow + x * 4
            return (pixels[offset], pixels[offset + 1], pixels[offset + 2])
        }
        func lightCorner(_ x: Int, _ y: Int) -> Bool {
            let (r, g, b) = rgb(x, y)
            return min(r, g, b) > 200
        }

        let (r, g, b) = rgb(6, side / 2)
        XCTAssertTrue(max(r, g, b) < 70 && lightCorner(6, 6) && lightCorner(side - 7, side - 7),
                      "\(language): missing fan silhouette in distance screenshot")
        var letterPixels = 0
        for y in 0..<side {
            for x in 0..<side {
                let (red, green, blue) = rgb(x, y)
                if red > 160 && green < 120 && (65...170).contains(blue) { letterPixels += 1 }
            }
        }
        XCTAssertGreaterThan(letterPixels, side * side / 100, "\(language): missing large lettering in distance screenshot")
    }

    private func launch(language: String = "ja", args: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        let region = ["ja": "ja_JP", "en": "en_US", "zh-Hans": "zh_CN", "zh-Hant": "zh_TW"][language] ?? "ja_JP"
        app.launchArguments = ["-seed", "-AppleLanguages", "(" + language + ")", "-AppleLocale", region] + args
        app.launch()
        return app
    }

    private func target(_ id: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    @discardableResult
    private func find(_ id: String, in app: XCUIApplication, scroll: String? = nil,
                      timeout: TimeInterval = 12, tappable: Bool = false,
                      file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        let element = self.target(id, in: app)
        let until = Date(timeIntervalSinceNow: timeout)
        _ = element.waitForExistence(timeout: min(2, timeout))
        repeat {
            if element.exists, !element.frame.isEmpty, element.isHittable || (!tappable && scroll == nil) { return element }
            if let scroll {
                let scrollView = app.scrollViews.matching(identifier: scroll).firstMatch
                let target = scrollView.exists ? scrollView : self.target(scroll, in: app)
                if target.waitForExistence(timeout: 1), !target.frame.isEmpty {
                    let middle = target.coordinate(withNormalizedOffset: CGVector(dx: 0.54, dy: 0.66))
                    let end = target.coordinate(withNormalizedOffset: CGVector(dx: 0.54, dy: 0.40))
                    middle.press(forDuration: 0.05, thenDragTo: end)
                }
            }
            RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.20))
        } while Date() < until
        XCTFail("Element not visible: " + id, file: file, line: line)
        return element
    }

    private func click(_ id: String, in app: XCUIApplication, scroll: String? = nil,
                       file: StaticString = #filePath, line: UInt = #line) {
        let button = app.buttons.matching(identifier: id).firstMatch
        if button.waitForExistence(timeout: 1), button.isHittable { button.tap(); return }
        self.find(id, in: app, scroll: scroll, tappable: true, file: file, line: line).tap()
    }

    private func shot(_ name: String, app: XCUIApplication) {
        self.shot(name, screenshot: app.screenshot())
    }

    private func shot(_ name: String, screenshot: XCUIScreenshot) {
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        self.add(attachment)
    }
}
