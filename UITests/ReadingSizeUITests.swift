import XCTest

/// The keys that change the reading size, pressed on a hardware keyboard: ⌘= and ⌘⇧= (the plus sign)
/// make the text larger, ⌘− smaller, ⌘0 puts it back. Runs against the fake core like the other tests.
///
/// What is measured is the frame of one line of text on screen, so a press that changed a number but
/// not the picture would fail here. Environment: the same as KeepEssenceUITests (`KE_LANG`,
/// `KE_SCREENSHOT_DIR`).
final class ReadingSizeUITests: XCTestCase {
    private let server = "http://127.0.0.1:8795"
    private var lang: String { ProcessInfo.processInfo.environment["KE_LANG"] ?? "zh-Hans" }
    private var zh: Bool { lang.hasPrefix("zh") }

    /// The steps of `ReadingScale.steps`, written out again on purpose: the test holds the app to them.
    private let steps: [Double] = [0.8, 0.9, 1.0, 1.1, 1.25, 1.4, 1.6, 1.8, 2.0]
    private let standard = 2   // index of 1.0

    /// Each test starts from the fake core's first state, whatever ran before it: what is on Today
    /// depends on what earlier tests did to it.
    override func setUp() {
        continueAfterFailure = false
        var request = URLRequest(url: URL(string: server + "/__reset")!)
        request.httpMethod = "POST"
        let done = expectation(description: "the fake core is back in its first state")
        var status = 0, problem = ""
        URLSession.shared.dataTask(with: request) { _, response, error in
            status = (response as? HTTPURLResponse)?.statusCode ?? 0
            problem = error?.localizedDescription ?? ""
            done.fulfill()
        }.resume()
        wait(for: [done], timeout: 10)
        XCTAssertEqual(status, 204, "POST \(server)/__reset: \(problem)")
    }

    private func shot(_ name: String) {
        let image = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: image)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        if let dir = ProcessInfo.processInfo.environment["KE_SCREENSHOT_DIR"], !dir.isEmpty {
            try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
            try? image.pngRepresentation.write(to: URL(fileURLWithPath: dir).appendingPathComponent(name + ".png"))
        }
    }

    private func launch(reset: Bool) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-KEServer", server, "-AppleLanguages", "(\(lang))", "-AppleLocale", zh ? "zh_CN" : "en_US"]
        if reset { app.launchArguments += ["-KEReset", "YES"] }
        app.launch()
        // In one test session, the first key sent to an app that was launched again never arrives (the
        // session's very first launch is not affected; a tap or a wait does not help, any key does). The
        // app cannot tell those launches apart, so this is taken to be the test tool's doing: one key
        // that is no shortcut goes first. See docs/pitfalls.md.
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 20))
        app.typeKey("k", modifierFlags: .command)
        return app
    }

    private enum Key { case larger, largerWithShift, smaller, standard }

    private func press(_ key: Key, in app: XCUIApplication) {
        switch key {
        case .larger: app.typeKey("=", modifierFlags: .command)
        case .largerWithShift: app.typeKey("=", modifierFlags: [.command, .shift])
        case .smaller: app.typeKey("-", modifierFlags: .command)
        case .standard: app.typeKey("0", modifierFlags: .command)
        }
    }

    /// The height of `element` once it has stopped changing: a press redraws the page.
    private func settledHeight(_ element: XCUIElement) -> CGFloat {
        var last = element.frame.height
        for _ in 0..<20 {
            usleep(150_000)
            let now = element.frame.height
            if abs(now - last) < 0.01 { return now }
            last = now
        }
        return last
    }

    /// Waits until the height of `element` is no longer `was`, then returns the settled height. When
    /// nothing changes within two seconds it returns `was`.
    private func heightAfterPress(_ element: XCUIElement, was: CGFloat) -> CGFloat {
        let deadline = Date().addingTimeInterval(2)
        while Date() < deadline {
            if abs(element.frame.height - was) > 0.01 { break }
            usleep(100_000)
        }
        return settledHeight(element)
    }

    /// Presses `key` and checks the one line of `element` against the step the app must now be on:
    /// its height is the standard height times that step (a line's height follows its font size).
    @discardableResult
    private func press(_ key: Key, expecting step: Int, of element: XCUIElement, standardHeight: CGFloat,
                       previous: CGFloat, in app: XCUIApplication, _ what: String) -> CGFloat {
        press(key, in: app)
        let height = heightAfterPress(element, was: previous)
        let want = standardHeight * CGFloat(steps[step])
        XCTAssertEqual(height, want, accuracy: max(1.5, want * 0.04), "\(what): the line should be \(steps[step])× the standard height \(standardHeight)")
        return height
    }

    /// Signed out, on the sign-in page: every key, the two ends, the way back, while a field is being
    /// typed in, and across a restart. The line measured is the server link, which stays on one line
    /// in both languages; the sentence above the field and the button must grow and shrink with it.
    func testReadingSizeKeysOnTheSignInPage() {
        var app = launch(reset: true)
        let prompt = app.staticTexts[zh ? "用受邀的邮箱登录。" : "Sign in with your invited email address."]
        XCTAssertTrue(prompt.waitForExistence(timeout: 20))
        let line = app.buttons["signin.server"]
        let send = app.buttons["signin.send"]
        let h0 = settledHeight(line)
        let prompt0 = settledHeight(prompt)
        let button0 = settledHeight(send)
        XCTAssertGreaterThan(h0, 10)
        shot("r0-sign-in-standard")

        // ⌘= six times: one step larger each time, each one visibly larger than the one before.
        var h = h0
        var sentence = prompt0
        for step in (standard + 1)..<steps.count {
            let next = press(.larger, expecting: step, of: line, standardHeight: h0, previous: h, in: app, "⌘= press \(step - standard)")
            XCTAssertGreaterThan(next, h + 1, "⌘= press \(step - standard) made the line taller")
            h = next
            let nextSentence = settledHeight(prompt)
            XCTAssertGreaterThan(nextSentence, sentence + 1, "⌘= press \(step - standard) made the sentence above the field taller")
            sentence = nextSentence
        }
        shot("r1-sign-in-largest")
        // The button is its words plus a padding that stays: it grew by what one line of its words grew.
        XCTAssertGreaterThan(settledHeight(send), button0 + 15, "the button grew with its words")
        XCTAssertTrue(send.isHittable, "the button is still on screen at the largest size")
        // At the largest step one more press changes nothing.
        XCTAssertEqual(press(.larger, expecting: steps.count - 1, of: line, standardHeight: h0, previous: h, in: app, "⌘= at the largest step"), h, accuracy: 0.01)

        // ⌘0: back to the first picture.
        XCTAssertEqual(press(.standard, expecting: standard, of: line, standardHeight: h0, previous: h, in: app, "⌘0"), h0, accuracy: 0.01)
        XCTAssertEqual(settledHeight(prompt), prompt0, accuracy: 0.01, "⌘0 put the sentence back")
        XCTAssertEqual(settledHeight(send), button0, accuracy: 0.01, "⌘0 put the button back")

        // ⌘⇧= is the plus sign of the common keyboards.
        h = press(.largerWithShift, expecting: standard + 1, of: line, standardHeight: h0, previous: h0, in: app, "⌘⇧=")
        h = press(.largerWithShift, expecting: standard + 2, of: line, standardHeight: h0, previous: h, in: app, "⌘⇧= again")

        // ⌘−: down through the standard and below it, two steps, and no further.
        for step in stride(from: standard + 1, through: 0, by: -1) {
            let next = press(.smaller, expecting: step, of: line, standardHeight: h0, previous: h, in: app, "⌘− to \(steps[step])×")
            XCTAssertLessThan(next, h - 0.5, "⌘− to \(steps[step])× made the line shorter")
            h = next
        }
        XCTAssertLessThan(h, h0 - 2, "⌘− goes below the standard size")
        XCTAssertLessThan(settledHeight(prompt), prompt0 - 2, "the sentence above the field is smaller than at the standard size")
        shot("r2-sign-in-smallest")
        XCTAssertEqual(press(.smaller, expecting: 0, of: line, standardHeight: h0, previous: h, in: app, "⌘− at the smallest step"), h, accuracy: 0.01)
        XCTAssertEqual(press(.standard, expecting: standard, of: line, standardHeight: h0, previous: h, in: app, "⌘0 from below"), h0, accuracy: 0.01)

        // While a field is being typed in the keys still change the size, and type nothing into it.
        let email = app.textFields["signin.email"]
        email.tap()
        email.typeText("reader@example.com")
        h = press(.larger, expecting: standard + 1, of: line, standardHeight: h0, previous: h0, in: app, "⌘= while typing")
        h = press(.smaller, expecting: standard, of: line, standardHeight: h0, previous: h, in: app, "⌘− while typing")
        XCTAssertEqual(email.value as? String, "reader@example.com", "the keys typed nothing into the field")

        // The size is kept on this device: after a restart it is where it was left.
        h = press(.larger, expecting: standard + 1, of: line, standardHeight: h0, previous: h, in: app, "⌘= before the restart")
        h = press(.larger, expecting: standard + 2, of: line, standardHeight: h0, previous: h, in: app, "⌘= twice before the restart")
        app.terminate()
        app = launch(reset: false)
        let again = app.buttons["signin.server"]
        XCTAssertTrue(again.waitForExistence(timeout: 20))
        let kept = settledHeight(again)
        XCTAssertEqual(kept, h0 * CGFloat(steps[standard + 2]), accuracy: max(1.5, h0 * 0.06), "the size is kept across a restart")
        XCTAssertEqual(press(.standard, expecting: standard, of: again, standardHeight: h0, previous: kept, in: app, "⌘0 after the restart"), h0, accuracy: 0.01)
    }

    private func signIn(_ app: XCUIApplication) {
        let email = app.textFields["signin.email"]
        XCTAssertTrue(email.waitForExistence(timeout: 20))
        email.tap()
        email.typeText("reader@example.com")
        app.buttons["signin.send"].tap()
        let code = app.textFields["signin.code"]
        XCTAssertTrue(code.waitForExistence(timeout: 10))
        code.tap()
        code.typeText("123456")
        XCTAssertTrue(app.buttons["tab.today"].waitForExistence(timeout: 15), "signed in and on the main page")
    }

    /// Drags a sheet down by one of its elements until it closes.
    private func dragDownToDismiss(_ element: XCUIElement, in app: XCUIApplication) {
        let from = element.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let to = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.99))
        from.press(forDuration: 0.05, thenDragTo: to, withVelocity: .fast, thenHoldForDuration: 0)
    }

    /// ⌘= from the standard size to the largest, holding every press to its step on the one line of `element`.
    private func pressToTheLargest(_ app: XCUIApplication, watching element: XCUIElement, _ what: String) {
        let h0 = settledHeight(element)
        var h = h0
        for step in (standard + 1)..<steps.count {
            h = press(.larger, expecting: step, of: element, standardHeight: h0, previous: h, in: app, "\(what): ⌘= press \(step - standard)")
        }
    }

    /// Signed in, at the largest size: the four entries keep their names in full, the buttons of a
    /// card do not run into each other, the keys work inside a sheet and on a pushed page, the large
    /// month keeps its numbers, and a note can be read to its last line.
    func testTheLargestSizeOnThePagesAndInASheet() {
        let app = launch(reset: true)
        signIn(app)
        let tabIds = ["tab.today", "tab.digest", "tab.notes", "tab.assistants"]
        let tabWords = zh ? ["今天", "每日摘要", "笔记", "助手设置"] : ["Today", "Daily digest", "Notes", "Assistants"]
        let title = app.scrollViews.staticTexts[tabWords[0]].firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["action.seen"].firstMatch.waitForExistence(timeout: 10))
        let title0 = settledHeight(title)
        let names = zip(tabIds, tabWords).map { app.buttons[$0].staticTexts[$1].firstMatch }
        let names0 = names.map { $0.frame }
        for n in names { XCTAssertTrue(n.exists) }
        shot("r3-today-standard")

        // Today at the largest size.
        pressToTheLargest(app, watching: title, "Today")
        XCTAssertEqual(settledHeight(title), title0 * 2, accuracy: title0 * 0.08, "the page title is twice its standard height")
        shot("r4-today-largest")

        // The names under the four entries: larger, but only as far as they fit (1.5×). A name that was
        // cut short would fill its entry from edge to edge; each one must leave room.
        let window = app.windows.firstMatch.frame
        var last: CGFloat = -1
        for (i, name) in names.enumerated() {
            let entry = app.buttons[tabIds[i]].frame
            let f = name.frame
            XCTAssertEqual(f.height, names0[i].height * 1.5, accuracy: 1.5, "\(tabWords[i]) is 1.5× its standard height, not more")
            XCTAssertEqual(f.width, names0[i].width * 1.5, accuracy: names0[i].width * 0.08 + 1, "\(tabWords[i]) is as wide as its words at 1.5×: all of it is drawn")
            XCTAssertLessThan(f.width, entry.width - 2, "\(tabWords[i]) leaves room in its entry, so it is not cut")
            XCTAssertGreaterThanOrEqual(f.minX, entry.minX)
            XCTAssertLessThanOrEqual(f.maxX, entry.maxX)
            XCTAssertGreaterThan(entry.minX, last - 0.5, "the four entries are side by side")
            last = entry.maxX
        }
        XCTAssertLessThanOrEqual(last, window.maxX + 0.5, "the four entries end inside the window")

        // The three buttons of the first analysis: each inside the card, none over another.
        let card = app.descendants(matching: .any).matching(identifier: "today.card").firstMatch
        XCTAssertTrue(card.buttons["action.deepdive"].firstMatch.exists, "the first analysis of the fake core has its three buttons")
        let buttons = ["action.deepdive", "action.not_interested", "action.seen"].map { card.buttons[$0].firstMatch.frame }
        for (i, a) in buttons.enumerated() {
            XCTAssertGreaterThanOrEqual(a.minX, card.frame.minX, "button \(i) starts inside the card")
            XCTAssertLessThanOrEqual(a.maxX, card.frame.maxX + 0.5, "button \(i) ends inside the card")
            for b in buttons[(i + 1)...] { XCTAssertFalse(a.intersects(b), "two buttons of a card overlap: \(a) \(b)") }
        }

        // A sheet takes the keys itself: with the status open, ⌘0 and ⌘= change what the sheet shows.
        let statusLine = app.descendants(matching: .any)["status.line"]
        for _ in 0..<4 where !statusLine.isHittable { app.swipeDown() }
        statusLine.tap()
        let headline = app.staticTexts[zh ? "2 个助手在干活" : "Assistants at work: 2"]
        XCTAssertTrue(headline.waitForExistence(timeout: 10), "the status sheet is open")
        let sheetLargest = settledHeight(headline)
        shot("r5-status-sheet-largest")
        press(.standard, in: app)
        let sheetStandard = heightAfterPress(headline, was: sheetLargest)
        // Half the height when the headline was on one line at the largest size, less when it had wrapped there.
        XCTAssertLessThanOrEqual(sheetStandard, sheetLargest * 0.55, "⌘0 inside a sheet puts its text back")
        press(.larger, in: app)
        XCTAssertEqual(heightAfterPress(headline, was: sheetStandard), sheetStandard * 1.1, accuracy: 1.2, "⌘= inside a sheet makes its text larger")
        press(.standard, in: app)
        _ = heightAfterPress(headline, was: sheetStandard * 1.1)
        XCTAssertEqual(settledHeight(title), title0, accuracy: 0.5, "the page behind the sheet followed")
        dragDownToDismiss(headline, in: app)
        XCTAssertTrue(headline.waitForNonExistence(timeout: 5))

        // Notes, at the largest size: the large month keeps its day numbers.
        app.buttons["tab.notes"].tap()
        let find = app.textFields["notes.find"]
        XCTAssertTrue(find.waitForExistence(timeout: 10))
        let notesTitle = app.scrollViews.staticTexts[tabWords[2]].firstMatch
        pressToTheLargest(app, watching: notesTitle, "Notes")
        shot("r6-notes-largest")
        let calendar = app.buttons["notes.calendar"]
        for _ in 0..<12 where !calendar.isHittable { app.swipeUp() }
        XCTAssertTrue(calendar.isHittable, "the month card can be reached at the largest size")
        calendar.tap()
        XCTAssertTrue(app.buttons["calendar.previous"].waitForExistence(timeout: 10), "the large month is open")
        let dayNumber = app.staticTexts["1"].firstMatch
        XCTAssertTrue(dayNumber.waitForExistence(timeout: 5), "the large month shows its day numbers")
        shot("r7-calendar-largest")
        dragDownToDismiss(app.buttons["calendar.previous"], in: app)
        XCTAssertTrue(app.buttons["calendar.previous"].waitForNonExistence(timeout: 5))

        // A note, still at the largest size: it scrolls to its last line, and the keys work on a pushed page.
        for _ in 0..<12 where !find.isHittable { app.swipeDown() }
        let note = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "判活：租约定上限，心跳定下限")).firstMatch
        for _ in 0..<8 where !note.isHittable { app.swipeUp() }
        XCTAssertTrue(note.isHittable)
        note.tap()
        let noteTitle = app.staticTexts["判活：租约定上限，心跳定下限"].firstMatch
        XCTAssertTrue(noteTitle.waitForExistence(timeout: 10))
        shot("r8-note-largest")
        // The note ends with its sources; the link of the last one is the last line of the page.
        let lastLine = app.buttons.matching(NSPredicate(format: "label == %@", "租约和心跳：两种判活的办法")).allElementsBoundByIndex.last
        XCTAssertNotNil(lastLine)
        for _ in 0..<12 where !(lastLine?.isHittable ?? false) { app.swipeUp() }
        XCTAssertTrue(lastLine?.isHittable ?? false, "the note scrolls to its last line at the largest size")
        shot("r9-note-largest-end")
        let end = lastLine!
        let endLargest = settledHeight(end)
        press(.standard, in: app)
        XCTAssertLessThan(heightAfterPress(end, was: endLargest), endLargest * 0.75, "⌘0 on a pushed page puts its text back")
    }
}
