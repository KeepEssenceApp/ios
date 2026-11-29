import XCTest
@testable import KeepCore

/// One test per decision taken on the internal QA issues. XCTest names cannot hold "#", so each
/// test is named `testQA<number>_…` and carries the issue's sentence above it.
final class QAIssuesTests: XCTestCase {
    private let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    private func item(_ json: String) throws -> Item {
        try KeepJSON.decoder().decode(Item.self, from: Data(json.utf8))
    }

    private func text(_ key: String, _ lang: String) throws -> String {
        let url = repo.appendingPathComponent("KeepCore/Sources/KeepCore/Resources/Localizable.xcstrings")
        let root = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        let strings = try XCTUnwrap(root["strings"] as? [String: [String: Any]])
        let unit = ((strings[key]?["localizations"] as? [String: Any])?[lang] as? [String: Any])?["stringUnit"] as? [String: Any]
        return try XCTUnwrap(unit?["value"] as? String, "\(key) has no \(lang)")
    }

    private let base = #""id":"i1","kind":"text","title":"A note","created_at":"2026-11-25T01:00:00Z","stage":"analysed""#

    /// QA #7: one retention control: the user's options, then "Never delete" as the last one.
    func testQA7_oneRetentionControlWithNeverDeleteLast() {
        XCTAssertEqual(Retention.choices(options: [7, 30, 90, 365]), [.days(7), .days(30), .days(90), .days(365), .never])
        XCTAssertEqual(Retention.choices(options: []), [.never])
        XCTAssertEqual(Retention.choices(options: [30, 30, 0]), [.days(30), .never])
    }

    /// QA #7: a kept item is never deleted; an item with an end date has its own days.
    func testQA7_aKeptItemIsNeverDeleted() throws {
        let kept = try item("{\(base),\"pinned\":true,\"days_left\":null,\"expiry_days\":null,\"tags\":[\"assistant:Built-in assistant\",\"expiry:90\",\"source:web\"]}")
        XCTAssertEqual(Retention.current(of: kept), .never)
        XCTAssertNil(Retention.until(kept))
        XCTAssertEqual(Retention.sentence(for: kept).key, "item.said.never")

        let dated = try item("{\(base),\"pinned\":false,\"days_left\":90,\"expiry_days\":90,\"tags\":[\"expiry:90\",\"source:web\"]}")
        XCTAssertEqual(Retention.current(of: dated), .days(90))
    }

    /// QA #32: how long an item is kept is decided when it is sorted. Until then no days are shown
    /// shown; a value the user chose before that is a decision and is shown.
    func testQA32_noDaysLeftBeforeTheItemIsSorted() throws {
        let fresh = #""id":"i2","kind":"text","title":"A note","created_at":"2026-11-25T07:00:00Z""#
        // Freshly saved: the core stores 30 as a placeholder. In a list (no tags) and on its page.
        let row = try item("{\(fresh),\"stage\":\"saved\",\"pinned\":false,\"days_left\":30}")
        XCTAssertFalse(Retention.decided(row))
        XCTAssertNil(Retention.daysLeft(of: row))
        let page = try item("{\(fresh),\"stage\":\"saved\",\"pinned\":false,\"days_left\":30,\"expiry_days\":30,\"tags\":[\"source:web\"]}")
        XCTAssertFalse(Retention.decided(page))
        XCTAssertNil(Retention.daysLeft(of: page))
        XCTAssertNil(Retention.current(of: page))

        // The user chose before sorting: the core lists the tag, and it is shown as decided.
        let chosen = try item("{\(fresh),\"stage\":\"saved\",\"pinned\":false,\"days_left\":90,\"expiry_days\":90,\"tags\":[\"expiry:90\",\"source:web\"]}")
        XCTAssertTrue(Retention.decided(chosen))
        XCTAssertEqual(Retention.daysLeft(of: chosen), 90)
        XCTAssertEqual(Retention.current(of: chosen), .days(90))
        let kept = try item("{\(fresh),\"stage\":\"saved\",\"pinned\":true,\"days_left\":null,\"expiry_days\":null,\"tags\":[\"source:web\"]}")
        XCTAssertTrue(Retention.decided(kept))
        XCTAssertEqual(Retention.current(of: kept), .never)
        XCTAssertNil(Retention.daysLeft(of: kept))

        // Sorted: the days are the dispatch step's decision and are shown, in a list too.
        for stage in ["triaged", "analysed"] {
            let sorted = try item("{\(fresh),\"stage\":\"\(stage)\",\"pinned\":false,\"days_left\":7,\"expiry_days\":7,\"tags\":[\"expiry:7\",\"source:web\"]}")
            XCTAssertTrue(Retention.decided(sorted))
            XCTAssertEqual(Retention.daysLeft(of: sorted), 7)
            XCTAssertEqual(Retention.current(of: sorted), .days(7))
            XCTAssertEqual(Retention.daysLeft(of: try item("{\(fresh),\"stage\":\"\(stage)\",\"days_left\":7}")), 7)
        }

        XCTAssertEqual(Retention.placeholderDays, 30)
        XCTAssertEqual(try text("item.decided_when_sorted", "en"), "Decided when it is sorted")
        XCTAssertEqual(try text("item.decided_when_sorted", "zh-Hans"), "初筛时定")
        XCTAssertEqual(try text("item.undecided_hint", "en"), "Unless you choose, how long this is kept is decided when the item is sorted: %lld days, or what your rules say.")
        XCTAssertEqual(try text("item.set_by_sorting", "en"), "Set when the item was sorted. Choose another to change it.")
    }

    /// QA #7: every retention change is said in one sentence that is exactly true: the days and the day it ends.
    func testQA7_theSentenceNamesTheDaysAndTheEndDate() throws {
        // The core's own moment wins when it gives one.
        let exact = try item("{\(base),\"pinned\":false,\"days_left\":90,\"expiry_days\":90,\"expires_at\":\"2027-02-23T01:00:00Z\"}")
        XCTAssertEqual(Retention.until(exact), KeepJSON.parseDate("2027-02-23T01:00:00Z"))
        let said = Retention.sentence(for: exact, locale: Locale(identifier: "en_GB"))
        XCTAssertEqual(said.key, "item.said.days")
        XCTAssertEqual(said.days, 90)
        XCTAssertTrue(try XCTUnwrap(said.date).contains("2027"), said.date ?? "")
        // A core that does not give it: counted from the days that are left.
        let now = try XCTUnwrap(KeepJSON.parseDate("2026-11-25T02:00:00Z"))
        let older = try item("{\(base),\"pinned\":false,\"days_left\":7,\"expiry_days\":7}")
        XCTAssertEqual(Retention.until(older, now: now), now.addingTimeInterval(7 * 86400))

        XCTAssertEqual(try text("item.said.days", "en"), "Kept for %1$lld days, until %2$@.")
        XCTAssertEqual(try text("item.said.never", "en"), "Never deleted.")
        XCTAssertEqual(try text("item.said.days", "zh-Hans"), "保留 %1$lld 天，到 %2$@ 删除。")
    }

    /// QA #7: no action is labelled with a bare "Keep" / 「收藏」; the labels say what happens.
    func testQA7_noBareKeepLabel() throws {
        XCTAssertEqual(try text("item.never_delete", "en"), "Never delete")
        XCTAssertEqual(try text("item.end_date", "en"), "Give it an end date")
        XCTAssertEqual(try text("item.never_delete", "zh-Hans"), "收藏（不过期）")
        XCTAssertEqual(try text("item.end_date", "zh-Hans"), "改回有期限")
        let url = repo.appendingPathComponent("KeepCore/Sources/KeepCore/Resources/Localizable.xcstrings")
        let root = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        let strings = try XCTUnwrap(root["strings"] as? [String: Any])
        for key in strings.keys {
            XCTAssertNotEqual(try text(key, "en"), "Keep", key)
            XCTAssertNotEqual(try text(key, "zh-Hans"), "收藏", key)
        }
    }

    /// QA #94 (rule A6, Cheney 2026-11-26): the user is not told that tags exist. No string of the
    /// interface says 标签 or "tag", and nothing in the app's own code reads an item's tags: that
    /// stays in KeepCore, which only reads the `expiry:` tag to know whether the user chose the days.
    func testQA94_theUserIsNeverToldAboutTags() throws {
        let url = repo.appendingPathComponent("KeepCore/Sources/KeepCore/Resources/Localizable.xcstrings")
        let root = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        let strings = try XCTUnwrap(root["strings"] as? [String: Any])
        XCTAssertFalse(strings.isEmpty)
        let mention = try NSRegularExpression(pattern: "标签|\\btags?\\b", options: .caseInsensitive)
        for key in strings.keys {
            for lang in ["en", "zh-Hans"] {
                let value = try text(key, lang)
                XCTAssertNil(mention.firstMatch(in: value, range: NSRange(value.startIndex..., in: value)), "\(key) (\(lang)): \(value)")
            }
        }
        // The views and the share sheet do not touch an item's tags.
        var swiftFiles: [URL] = []
        for folder in ["App", "ShareExtension"] {
            let enumerator = FileManager.default.enumerator(at: repo.appendingPathComponent(folder), includingPropertiesForKeys: nil)
            while let f = enumerator?.nextObject() as? URL {
                if f.pathExtension == "swift" { swiftFiles.append(f) }
            }
        }
        XCTAssertFalse(swiftFiles.isEmpty)
        for f in swiftFiles {
            let code = try String(contentsOf: f, encoding: .utf8)
            XCTAssertFalse(code.contains(".tags") || code.contains("visibleTags"), "\(f.lastPathComponent) reads or shows tags")
        }
    }

    /// QA #9: "Analysed by" never offers nobody; it lists every assistant that can analyse, and the current one.
    func testQA9_analysedByListsEveryAnalyserAndTheCurrentOne() {
        func a(_ id: String, _ kind: String, _ steps: [Step]) -> Assistant {
            Assistant(id: id, name: id.uppercased(), kind: kind, steps: steps, builtIn: id == "w", connectedAt: nil, lastSeenAt: nil, runsAt: nil)
        }
        let all = [a("w", "scheduled", [.analysis, .digest]), a("s", "scheduled", [.analysis, .deepRead]), a("c", "chat", [.deepDive]), a("d", "scheduled", [.digest])]
        XCTAssertEqual(Analysers.candidates(all, current: NamedRef(id: "w", name: "W")).map(\.id), ["w", "s"])
        // The one it is with now stays in the list even when it no longer analyses.
        XCTAssertEqual(Analysers.candidates(all, current: NamedRef(id: "d", name: "D")).map(\.id), ["w", "s", "d"])
        // Not dispatched yet: no made-up entry.
        XCTAssertEqual(Analysers.candidates(all, current: nil).map(\.id), ["w", "s"])
        XCTAssertEqual(try text("item.not_assigned", "en"), "Not assigned yet")
    }

    /// QA #14: a product that was not verified gets no tab; it is named in one line.
    func testQA14_unverifiedProductsGetNoTab() throws {
        XCTAssertEqual(ConnectProducts.verified.map(\.id), ["claude", "chatgpt", "gemini", "own"])
        XCTAssertTrue(ConnectProducts.verified.allSatisfy { $0.steps > 0 })
        XCTAssertEqual(ConnectProducts.unverified, ["Muse"])
        // Every tab has its steps written, in both languages; nothing is written for Muse.
        for p in ConnectProducts.verified {
            for i in 1...p.steps { for lang in ["en", "zh-Hans"] { XCTAssertFalse(try text("connect.\(p.id).\(i)", lang).isEmpty) } }
        }
        let catalog = try String(contentsOf: repo.appendingPathComponent("KeepCore/Sources/KeepCore/Resources/Localizable.xcstrings"), encoding: .utf8)
        XCTAssertFalse(catalog.contains("connect.muse."))
        XCTAssertEqual(String(format: try text("connect.unverified_list", "en"), "Muse"), "Not verified yet: Muse.")
        XCTAssertEqual(String(format: try text("connect.unverified_list", "zh-Hans"), "Muse"), "待验证：Muse。")
    }

    /// QA #118: the connect page names the built-in assistant's work, puts Claude first, says per product what it
    /// needs (account, who starts, which box), how each end shows it worked and what to do when it did not,
    /// and never calls a product verified. The sentences quote the interface's own labels, built from them here.
    func testQA118_theConnectPageSaysWhatEachProductNeedsAndHowToTellItWorked() throws {
        let langs = ["en", "zh-Hans"]
        XCTAssertEqual(ConnectProducts.verified.first?.id, "claude")
        XCTAssertEqual(ConnectProducts.verified.first?.steps, 5)
        // Every product has all of its sentences, in both languages.
        for p in ConnectProducts.verified {
            for lang in langs {
                for k in ["kind", "for", "starts", "field", "done", "retry"] { XCTAssertFalse(try text("connect.\(p.id).\(k)", lang).isEmpty, "\(p.id).\(k) \(lang)") }
                for i in 1...p.notes { XCTAssertFalse(try text("connect.\(p.id).note.\(i)", lang).isEmpty) }
            }
        }
        // Each product says its own account, its own starting end and its own box.
        for k in ["for", "starts", "field"] {
            for lang in langs { XCTAssertEqual(Set(try ConnectProducts.verified.map { try text("connect.\($0.id).\(k)", lang) }).count, 4, "\(k) \(lang)") }
        }
        XCTAssertTrue(try text("connect.claude.field", "en").contains("remote MCP server URL"))
        XCTAssertTrue(try text("connect.chatgpt.field", "en").contains("Server URL"))
        XCTAssertTrue(try text("connect.own.starts", "zh-Hans").contains("不是在 KeepEssence 里点"))
        // Claude's branch: Customize, the authentication choice, the empty request headers, a team plan.
        XCTAssertTrue(try text("connect.claude.1", "en").contains("Customize → Connectors"))
        XCTAssertTrue(try text("connect.claude.3", "en").contains("Sign in now"))
        XCTAssertTrue(try text("connect.claude.3", "en").contains("Request headers"))
        XCTAssertTrue(try text("connect.claude.note.1", "en").contains("Organization settings → Connectors"))
        // The entry says what the built-in assistant already does.
        XCTAssertTrue(try text("assistants.connect_intro", "en").hasPrefix("The built-in assistant already does the analysis and the daily digest"))
        XCTAssertTrue(try text("assistants.connect_intro", "zh-Hans").hasPrefix("内置助手已经在做解读和每日摘要，不接也能用。"))
        // The after-sentences are built from labels the interface really has.
        let list = String(format: try text("connect.after.in_list.text", "en"), try text("assistant.chat", "en"), try text("status.state.never", "en"))
        XCTAssertTrue(list.contains("marked “Chat”"))
        XCTAssertTrue(list.contains("reads “Has not come yet”"))
        let next = String(format: try text("connect.after.next.chat", "zh-Hans"), try text("roles.title", "zh-Hans"), try text("roles.deep_dive", "zh-Hans"))
        XCTAssertTrue(next.contains("在「谁做哪一步」里把「缺省深挖助手」选成它"))
        let refused = String(format: try text("connect.fail.refused", "en"), try text("action.refuse", "en"), "Claude")
        XCTAssertEqual(refused, "You pressed “Refuse”: Claude does not connect.")
        // Success is the call, not the list: an empty list counts, and the three places the core takes candidates from
        // are named (the deep-dive queue, the latest daily digest's worth list, analysed items not in a digest yet).
        // The core does not need a digest for a candidate (internal-qa #118, core v1.12.2 listDeepDiveCandidates).
        // And a reply is not a call: an assistant can answer "there are none" in words without asking at all. So the
        // call counts only when the product shows that the list came back, and a reply alone leaves it unconfirmed;
        // the sentence does not say "failed" and does not send anyone to call details, which not every product shows
        // (Project's ruling on internal-qa #118, comment 7247842606).
        let zhResult = try text("connect.done.result", "zh-Hans")
        XCTAssertTrue(zhResult.hasPrefix("如果产品显示 KeepEssence 已成功返回候选列表，这次调用就成功了。返回空列表也算成功。只看到助手的文字答复时，这次调用仍未确认。"))
        XCTAssertTrue(zhResult.contains("深挖队列") && zhResult.contains("最近一份每日摘要") && zhResult.contains("已解读、还没进每日摘要的条目"))
        let enResult = try text("connect.done.result", "en")
        XCTAssertTrue(enResult.hasPrefix("If the product shows that KeepEssence returned a candidate list successfully, the call worked. An empty list counts. If all you see is the assistant's reply, the call is still unconfirmed."))
        XCTAssertTrue(enResult.contains("the deep-dive queue") && enResult.contains("the latest daily digest") && enResult.contains("not in a daily digest yet"))
        for key in try connectKeys() {
            for lang in langs {
                let s = try text(key, lang)
                XCTAssertFalse(s.contains("它会说没有") || s.contains("it says there are none") || s.contains("它列出条目就通了") || s.contains("If it lists items, it works"), "\(key) \(lang)")
                // The sentences that took a reply for a call stay out, and so do the two the ruling rules out.
                XCTAssertFalse(s.contains("它答复了，没有报错") || s.contains("也没有说连不上或要重新授权") || s.contains("answers without an error") || s.contains("does not say it cannot connect"), "\(key) \(lang)")
                XCTAssertFalse(s.contains("调用失败") || s.contains("调用详情") || s.lowercased().contains("the call failed") || s.lowercased().contains("call details"), "\(key) \(lang)")
            }
        }
        // "Has come" only says it connected; no sentence says the assistant came for something.
        XCTAssertFalse(try text("connect.after.in_list.text", "zh-Hans").contains("取过"))
        XCTAssertTrue(try text("connect.after.in_list.text", "zh-Hans").contains("不说明某一次调用成功"))
        XCTAssertTrue(try text("connect.after.in_list.text", "en").contains("not that a call worked"))
        // Nothing says a product is verified, apart from the line that says it is not.
        let catalog = try String(contentsOf: repo.appendingPathComponent("KeepCore/Sources/KeepCore/Resources/Localizable.xcstrings"), encoding: .utf8)
        XCTAssertFalse(catalog.contains("已验证"))
        for key in try connectKeys() {
            XCTAssertFalse(try text(key, "en").lowercased().replacingOccurrences(of: "not verified", with: "").contains("verified"), key)
            XCTAssertFalse(try text(key, "zh-Hans").contains("已验证"), key)
        }
    }

    private func connectKeys() throws -> [String] {
        let url = repo.appendingPathComponent("KeepCore/Sources/KeepCore/Resources/Localizable.xcstrings")
        let root = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        let strings = try XCTUnwrap(root["strings"] as? [String: Any])
        return strings.keys.filter { $0.hasPrefix("connect.") }.sorted()
    }

    /// QA #16: with no daily digest the page says when it comes, what it needs and where today's analyses are.
    func testQA16_theEmptyDigestPageSaysWhenAndWhy() throws {
        XCTAssertEqual(DigestEmpty.key(reason: "not_yet_time"), "digest.none.not_yet_time")
        XCTAssertEqual(DigestEmpty.key(reason: "nothing_analysed"), "digest.none.nothing_analysed")
        XCTAssertEqual(DigestEmpty.key(reason: "no_assistant"), "digest.none.no_assistant")
        XCTAssertEqual(DigestEmpty.key(reason: "waiting_for_assistant"), "digest.none.waiting")
        XCTAssertEqual(DigestEmpty.key(reason: nil), "digest.none")
        for reason in ["not_yet_time", "nothing_analysed", "no_assistant", "waiting_for_assistant", nil] as [String?] {
            let key = DigestEmpty.key(reason: reason)
            for lang in ["en", "zh-Hans"] {
                let s = try text(key, lang)
                // The hour and the time zone are named exactly where the sentence is about time.
                XCTAssertEqual(s.contains("%@"), DigestEmpty.namesTime(reason: reason), "\(key) \(lang)")
                XCTAssertEqual(s.contains("21:00"), DigestEmpty.namesTime(reason: reason), "\(key) \(lang)")
            }
        }
        let en = String(format: try text("digest.none.not_yet_time", "en"), "Australia/Sydney")
        XCTAssertTrue(en.contains("after 21:00 (Australia/Sydney)"))
        XCTAssertTrue(en.contains("at least one analysed item"))
        XCTAssertTrue(en.contains("in Today"))
        // Nothing offers to write one on request.
        for key in ["digest.none", "digest.none.not_yet_time", "digest.none.nothing_analysed", "digest.none.no_assistant", "digest.none.waiting"] {
            XCTAssertFalse(try text(key, "en").lowercased().contains("now"), key)
        }
    }
}
