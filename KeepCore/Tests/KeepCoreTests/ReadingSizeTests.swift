import SwiftUI
import XCTest
@testable import KeepCore
#if canImport(UIKit)
import UIKit
private typealias PlatformFont = UIFont
#else
import AppKit
private typealias PlatformFont = NSFont
#endif

/// The steps of the reading size, the keys that move between them, and where the size is kept.
final class ReadingScaleTests: XCTestCase {
    func testTheStepsRunFromFourFifthsToTwiceAndEachOneShows() {
        let steps = ReadingScale.steps
        XCTAssertEqual(steps, steps.sorted(), "smallest first")
        XCTAssertEqual(Set(steps).count, steps.count)
        XCTAssertEqual(ReadingScale.smallest, 0.8)
        XCTAssertEqual(ReadingScale.largest, 2.0)
        XCTAssertTrue(steps.contains(ReadingScale.standard))
        XCTAssertEqual(ReadingScale.standard, 1.0, "the standard is the size of tokens.css")
        XCTAssertTrue(steps.contains(1.25))
        // One press is a change the eye sees, and not a jump: 10 to 15 percent.
        for (a, b) in zip(steps, steps.dropFirst()) {
            let ratio = b / a
            XCTAssertGreaterThanOrEqual(ratio, 1.10 - 1e-9, "\(a) to \(b)")
            XCTAssertLessThanOrEqual(ratio, 1.15 + 1e-9, "\(a) to \(b)")
        }
        XCTAssertEqual(ReadingScale.fixedWidthLimit, 1.5)
    }

    func testOnePressIsOneStepAndTheEndsHold() {
        var scale = ReadingScale.standard
        var seen = [scale]
        for _ in 0..<20 {
            let next = ReadingScale.apply(.larger, to: scale)
            if next == scale { break }
            scale = next
            seen.append(scale)
        }
        XCTAssertEqual(seen, [1.0, 1.1, 1.25, 1.4, 1.6, 1.8, 2.0])
        XCTAssertEqual(ReadingScale.apply(.larger, to: 2.0), 2.0, "the largest step holds")

        scale = ReadingScale.standard
        seen = [scale]
        for _ in 0..<20 {
            let next = ReadingScale.apply(.smaller, to: scale)
            if next == scale { break }
            scale = next
            seen.append(scale)
        }
        XCTAssertEqual(seen, [1.0, 0.9, 0.8], "smaller works from the standard size too")
        XCTAssertEqual(ReadingScale.apply(.smaller, to: 0.8), 0.8, "the smallest step holds")

        // Up and down the same way.
        for step in ReadingScale.steps.dropLast() {
            XCTAssertEqual(ReadingScale.apply(.smaller, to: ReadingScale.apply(.larger, to: step)), step)
        }
        // The standard is one press away from anywhere.
        for step in ReadingScale.steps { XCTAssertEqual(ReadingScale.apply(.standard, to: step), 1.0) }
    }

    func testAValueThatIsNoStepIsTakenToTheNearestOne() {
        XCTAssertEqual(ReadingScale.nearest(1.3), 1.25)
        XCTAssertEqual(ReadingScale.nearest(5), 2.0)
        XCTAssertEqual(ReadingScale.nearest(0.1), 0.8)
        for bad in [0, -1, Double.nan, .infinity] { XCTAssertEqual(ReadingScale.nearest(bad), 1.0, "\(bad)") }
        XCTAssertEqual(ReadingScale.apply(.larger, to: 1.3), 1.4, "a press from a value between steps goes on from the nearest")
    }

    /// ⌘+ is ⌘⇧= on the common keyboards, so ⌘= counts too; ⌘− and ⌘0. Nothing else.
    func testTheKeys() {
        XCTAssertEqual(ReadingScale.change(input: "=", shift: false), .larger)
        XCTAssertEqual(ReadingScale.change(input: "=", shift: true), .larger)
        XCTAssertEqual(ReadingScale.change(input: "+", shift: false), .larger)
        XCTAssertEqual(ReadingScale.change(input: "+", shift: true), .larger)
        XCTAssertEqual(ReadingScale.change(input: "-", shift: false), .smaller)
        XCTAssertEqual(ReadingScale.change(input: "0", shift: false), .standard)
        XCTAssertNil(ReadingScale.change(input: "-", shift: true))
        XCTAssertNil(ReadingScale.change(input: "0", shift: true))
        XCTAssertNil(ReadingScale.change(input: "1", shift: false))
        XCTAssertNil(ReadingScale.change(input: "k", shift: false))
        // No key is listed twice: a press must be one step.
        let keys = ReadingScale.shortcuts.map { "\($0.input)|\($0.shift)" }
        XCTAssertEqual(Set(keys).count, keys.count)
        XCTAssertEqual(ReadingScale.shortcuts.count, 6)
        for s in ReadingScale.shortcuts { XCTAssertEqual(s.input.count, 1, "one character: \(s.input)") }
        XCTAssertEqual(Set(ReadingScale.shortcuts.map(\.change)), Set(ReadingScale.Change.allCases))
    }

    func testTheSizeIsKeptAndTheStandardIsKeptAsNothing() throws {
        let suite = "ke-reading-size-tests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        XCTAssertEqual(ReadingScale.stored(in: defaults), 1.0, "nothing kept is the standard")
        ReadingScale.store(1.4, in: defaults)
        XCTAssertEqual(ReadingScale.stored(in: defaults), 1.4)
        XCTAssertEqual(defaults.object(forKey: ReadingScale.defaultsKey) as? Double, 1.4)
        ReadingScale.store(0.8, in: defaults)
        XCTAssertEqual(ReadingScale.stored(in: defaults), 0.8)
        ReadingScale.store(1.0, in: defaults)
        XCTAssertNil(defaults.object(forKey: ReadingScale.defaultsKey), "the standard leaves nothing behind")
        XCTAssertEqual(ReadingScale.stored(in: defaults), 1.0)

        // What another build kept, or something that is no number, never becomes a size off the steps.
        defaults.set(1.3, forKey: ReadingScale.defaultsKey)
        XCTAssertEqual(ReadingScale.stored(in: defaults), 1.25)
        defaults.set(40.0, forKey: ReadingScale.defaultsKey)
        XCTAssertEqual(ReadingScale.stored(in: defaults), 2.0)
        defaults.set("large", forKey: ReadingScale.defaultsKey)
        XCTAssertEqual(ReadingScale.stored(in: defaults), 1.0)
    }
}

/// The text styles of the theme: at the standard scale they are the sizes of tokens.css, and they
/// follow the scale as far as their place allows.
final class TextStyleTests: XCTestCase {
    private var all: [(String, Theme.TextStyle, CGFloat, Font.Weight?)] {
        [("display", Theme.display, 32, .bold), ("title", Theme.title, 26, .semibold), ("subtitle", Theme.subtitle, 20, .semibold),
         ("item", Theme.item, 17, .semibold), ("body", Theme.body, 16, nil), ("bodyStrong", Theme.bodyStrong, 16, .semibold),
         ("secondary", Theme.secondary, 14, nil), ("caption", Theme.caption, 13, nil), ("tab", Theme.tab, 11, nil)]
    }

    func testAtTheStandardScaleEveryStyleIsWhatItWas() {
        for (name, style, size, weight) in all {
            XCTAssertEqual(style.size(at: 1), size, name)
            XCTAssertEqual(style.weight, weight, name)
            XCTAssertNil(style.design, name)
            XCTAssertEqual(style.font(at: 1), Font.system(size: size, weight: weight, design: nil), "\(name) is the font it has always been")
        }
        // The fonts the views used to build by hand.
        XCTAssertEqual(Theme.secondary.weight(.semibold).font(at: 1), Font.system(size: 14, weight: .semibold))
        XCTAssertEqual(Theme.secondary.monospaced().font(at: 1), Font.system(size: 14, design: .monospaced))
        XCTAssertEqual(Theme.title.monospaced().font(at: 1), Font.system(size: 26, weight: .semibold, design: .monospaced))
        XCTAssertEqual(Theme.caption.monospaced().font(at: 1), Font.system(size: 13, design: .monospaced))
        XCTAssertEqual(Theme.tab.weight(.semibold).font(at: 1), Font.system(size: 11, weight: .semibold))
        XCTAssertEqual(Theme.brand(size: 28).font(at: 1), Font.system(size: 28, weight: .bold))
        XCTAssertEqual(Theme.lineSpacing, 4)
    }

    func testEveryStyleFollowsTheScale() {
        for (name, style, size, _) in all where name != "tab" {
            for scale in ReadingScale.steps {
                XCTAssertEqual(style.size(at: scale), size * CGFloat(scale), accuracy: 1e-9, "\(name) at \(scale)")
            }
        }
        XCTAssertEqual(Theme.body.size(at: 1.25), 20)
        XCTAssertEqual(Theme.body.size(at: 2), 32)
        XCTAssertEqual(Theme.body.size(at: 0.8), 12.8, accuracy: 1e-9)
        XCTAssertEqual(Theme.body.font(at: 2), Font.system(size: 32))
    }

    func testTextOfFixedWidthStopsWhereItFitsAndTheLogoNeverMoves() {
        XCTAssertEqual(Theme.tab.follows, 0.8...1.5)
        XCTAssertEqual(Theme.body.follows, 0.8...2.0)
        XCTAssertEqual(Theme.tab.size(at: 1.4), 11 * 1.4, accuracy: 1e-9)
        XCTAssertEqual(Theme.tab.size(at: 1.5), 16.5)
        XCTAssertEqual(Theme.tab.size(at: 2), 16.5, "the names under the entries stop at 1.5×")
        XCTAssertEqual(Theme.tab.size(at: 0.8), 8.8, accuracy: 1e-9, "and still get smaller")
        let day = Theme.caption.limited(to: ReadingScale.fixedWidthLimit)
        XCTAssertEqual(day.size(at: 2), 19.5)
        XCTAssertEqual(day.size(at: 0.8), 13 * 0.8, accuracy: 1e-9)
        // The name beside the mark is part of the logo: the same size at every step, as the mark is.
        for scale in ReadingScale.steps {
            XCTAssertEqual(Theme.brand(size: 28).size(at: scale), 28)
            XCTAssertEqual(Theme.brand(size: Theme.Size.body).size(at: scale), 16)
        }
    }

    func testALineLimitCountsLinesAtTheStandardSize() {
        for scale in [0.8, 0.9, 1.0] {
            XCTAssertEqual(Theme.lines(1, at: scale), 1)
            XCTAssertEqual(Theme.lines(2, at: scale), 2)
        }
        XCTAssertEqual(Theme.lines(1, at: 1.1), 2)
        XCTAssertEqual(Theme.lines(1, at: 2), 2)
        XCTAssertEqual(Theme.lines(2, at: 1.25), 3)
        XCTAssertEqual(Theme.lines(2, at: 2), 4)
    }

    /// The name under an entry is drawn in a quarter of the window. At its limit the longest one, in the
    /// weight of the selected entry, still fits a quarter of the narrowest phone (375 points).
    func testTheNamesOfTheFourEntriesFitAtTheirLimit() throws {
        let url = RepoPaths.root.appendingPathComponent("KeepCore/Sources/KeepCore/Resources/Localizable.xcstrings")
        let root = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        let strings = try XCTUnwrap(root["strings"] as? [String: [String: Any]])
        let font = PlatformFont.systemFont(ofSize: Theme.tab.size(at: ReadingScale.largest), weight: .semibold)
        var measured = 0
        for key in ["tab.today", "tab.digest", "tab.notes", "tab.assistants"] {
            for lang in ["zh-Hans", "en"] {
                let unit = ((strings[key]?["localizations"] as? [String: Any])?[lang] as? [String: Any])?["stringUnit"] as? [String: Any]
                let name = try XCTUnwrap(unit?["value"] as? String, "\(key) \(lang)")
                let width = (name as NSString).size(withAttributes: [.font: font]).width
                XCTAssertLessThanOrEqual(width, 375.0 / 4, "\(name) is \(width) points wide at \(font.pointSize) pt")
                measured += 1
            }
        }
        XCTAssertEqual(measured, 8)
    }
}

/// The views hold to the theme: no view names a font size, a line spacing or a line limit that would
/// stay behind when the text grows, and every sheet takes the reading-size keys.
final class ReadingSizeSourceTests: XCTestCase {
    private func sources(_ folders: [String]) throws -> [(path: String, lines: [String])] {
        var out: [(String, [String])] = []
        for folder in folders {
            let root = RepoPaths.root.appendingPathComponent(folder)
            let walker = try XCTUnwrap(FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil), "no \(folder) folder")
            for case let url as URL in walker where url.pathExtension == "swift" {
                let text = try String(contentsOf: url, encoding: .utf8)
                out.append((folder + "/" + url.lastPathComponent, text.components(separatedBy: "\n")))
            }
        }
        XCTAssertFalse(out.isEmpty, "no Swift sources read")
        return out
    }

    private func isComment(_ line: String) -> Bool { line.trimmingCharacters(in: .whitespaces).hasPrefix("//") }

    /// Every `.font(` takes a text style of the theme. A font built in a view (`.system(size:`, a system
    /// text style, a UIFont) would not follow the reading size.
    func testEveryFontIsATextStyleOfTheTheme() throws {
        var fonts = 0
        for file in try sources(["App/Sources", "ShareExtension"]) {
            for (i, line) in file.lines.enumerated() where !isComment(line) {
                let at = "\(file.path):\(i + 1): \(line.trimmingCharacters(in: .whitespaces))"
                for banned in [".system(size", "Font.system", "Font.custom", "UIFont", ".dynamicTypeSize(", "Font = ", ": Font"] {
                    XCTAssertFalse(line.contains(banned), "a font of its own (\(banned)): \(at)")
                }
                var rest = Substring(line)
                while let r = rest.range(of: ".font(") {
                    fonts += 1
                    let argument = rest[r.upperBound...]
                    // `Theme.body`, `small ? Theme.secondary… : Theme.bodyStrong`, or the style a component was given (`font`).
                    let fromTheTheme = argument.hasPrefix("Theme.") || argument.hasPrefix("font)")
                        || argument.range(of: #"^[a-z<=> 0-9]+\? Theme\.[A-Za-z.()]+ : Theme\."#, options: .regularExpression) != nil
                    XCTAssertTrue(fromTheTheme, "a font that is not a text style of the theme: \(at)")
                    rest = argument
                }
            }
        }
        XCTAssertGreaterThan(fonts, 120, "the scan must have read the views")
    }

    /// Line spacing grows with the text, and a line limit counts lines at the standard size. The two
    /// limits that stay as written are named here.
    func testSpacingAndLineLimitsFollowTheScale() throws {
        var scaledSpacing = 0, scaledLimits = 0, fixedLimits: [String] = []
        for file in try sources(["App/Sources", "ShareExtension"]) {
            for (i, line) in file.lines.enumerated() where !isComment(line) {
                let at = "\(file.path):\(i + 1): \(line.trimmingCharacters(in: .whitespaces))"
                if line.contains(".lineSpacing(") {
                    XCTAssertTrue(line.contains(".lineSpacing(scaled: Theme.lineSpacing)"), "line spacing that does not follow the text: \(at)")
                    scaledSpacing += 1
                }
                if line.contains(".lineLimit(scaled: ") { scaledLimits += 1 } else if line.contains(".lineLimit(") { fixedLimits.append(at) }
            }
        }
        XCTAssertEqual(scaledSpacing, 5)
        XCTAssertEqual(scaledLimits, 5)
        // The name under an entry is one line (it stops growing instead); the original text of an item is
        // capped at 40 lines whatever the size.
        XCTAssertEqual(fixedLimits.count, 2, "\(fixedLimits)")
        XCTAssertTrue(fixedLimits.contains { $0.contains("KeepEssenceApp.swift") && $0.contains("Theme.tab") && $0.contains(".lineLimit(1).minimumScaleFactor(") }, "\(fixedLimits)")
        XCTAssertTrue(fixedLimits.contains { $0.contains("TodayView.swift") && $0.contains(".lineLimit(40)") }, "\(fixedLimits)")
    }

    /// The page under a sheet gets no keys while the sheet is up, so the root and every sheet carry them.
    /// Views present a sheet with `keepSheet`; `sheet` itself is written in ReadingSize.swift only.
    func testTheRootAndEverySheetCarryTheKeys() throws {
        var kept = 0
        for file in try sources(["App/Sources"]) {
            let own = file.path.hasSuffix("/ReadingSize.swift")
            for (i, line) in file.lines.enumerated() where !isComment(line) {
                let at = "\(file.path):\(i + 1): \(line.trimmingCharacters(in: .whitespaces))"
                for other in [".fullScreenCover(", ".popover("] {
                    XCTAssertFalse(line.contains(other), "a presentation without the reading-size keys: \(at)")
                }
                if line.contains(".keepSheet(") { kept += 1 }
                guard line.contains(".sheet(") else { continue }
                XCTAssertTrue(own, "a sheet without the reading-size keys (use keepSheet): \(at)")
                XCTAssertTrue(line.contains(".readingSize(model)"), "keepSheet must give its sheet the reading size: \(at)")
            }
        }
        XCTAssertEqual(kept, 8, "the sheets of the app")

        let app = try String(contentsOf: RepoPaths.root.appendingPathComponent("App/Sources/KeepEssenceApp.swift"), encoding: .utf8)
        XCTAssertTrue(app.contains("RootView()\n                .readingSize(model)"), "the root of the app carries the reading size")
        let keys = try String(contentsOf: RepoPaths.root.appendingPathComponent("App/Sources/ReadingSize.swift"), encoding: .utf8)
        XCTAssertEqual(keys.components(separatedBy: ".sheet(").count - 1, 2, "both kinds of sheet")
        XCTAssertTrue(keys.contains("ForEach(Array(ReadingScale.shortcuts.enumerated())"), "the keys are the ones of ReadingScale.shortcuts")
        XCTAssertTrue(keys.contains(".keyboardShortcut(KeyEquivalent(Character(key.input)), modifiers: key.shift ? [.command, .shift] : .command)"))
    }
}
