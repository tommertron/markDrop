import XCTest
@testable import MarkDropCore

final class BookmarkFileTests: XCTestCase {
    let sample = """
    # Work Bookmarks

    <!--
    - [Not a bookmark](https://comment.example) · 2026-01-01
    -->

    - [Top level](https://top.example)

    ## Finance Systems
    - ⭐️ [NetSuite](https://netsuite.example) — prod · 2026-12-12
    - [Stripe](https://stripe.example) · 2025-03-04
    * ⭐ [Bare star](https://bare.example)
    - ★ [Wiki](https://en.wikipedia.org/wiki/Foo_(bar)) - a note

    ### Reporting
    - [Looker](https://looker.example) · 2024-01-02

    ## Tools
    Some prose that is not a bookmark.
    - [Jira](https://jira.example)
    """

    func testParse() {
        let f = BookmarkFile(text: sample)
        XCTAssertEqual(f.all.count, 7)
        XCTAssertEqual(f.root.bookmarks.map(\.title), ["Top level"])
        XCTAssertEqual(f.root.children.map(\.name), ["Finance Systems", "Tools"])
        XCTAssertEqual(f.root.children[0].children.map(\.name), ["Reporting"])
        XCTAssertEqual(f.favourites.map(\.title), ["NetSuite", "Bare star", "Wiki"])

        let ns = f.all.first { $0.title == "NetSuite" }!
        XCTAssertEqual(ns.note, "prod")
        XCTAssertEqual(ns.date, "2026-12-12")
        XCTAssertEqual(ns.folderPath, ["Finance Systems"])

        let wiki = f.all.first { $0.title == "Wiki" }!
        XCTAssertEqual(wiki.url, "https://en.wikipedia.org/wiki/Foo_(bar)")
        XCTAssertEqual(wiki.note, "a note")
        XCTAssertNil(wiki.date)

        XCTAssertEqual(f.all.first { $0.title == "Looker" }!.folderPath, ["Finance Systems", "Reporting"])
    }

    func testRoundTripUntouched() {
        let f = BookmarkFile(text: sample)
        XCTAssertEqual(f.text, sample + "\n")
    }

    func testToggleFavouriteRewritesOnlyThatLine() throws {
        var f = BookmarkFile(text: sample)
        let stripe = f.all.first { $0.title == "Stripe" }!
        var u = stripe; u.favourite = true; u.date = "2026-12-13"
        try f.update(stripe, to: u)
        XCTAssertEqual(f.lines[stripe.lineIndex], "- ⭐️ [Stripe](https://stripe.example) · 2026-12-13")
        XCTAssertEqual(f.lines.count, BookmarkFile(text: sample).lines.count)
        XCTAssertEqual(f.favourites.count, 4)
    }

    func testAddToExistingFolderGoesAfterItsLastItem() {
        var f = BookmarkFile(text: sample)
        f.add(Bookmark(title: "New", url: "https://new.example", date: "2026-12-12"), to: ["Finance Systems"])
        let new = f.all.first { $0.title == "New" }!
        XCTAssertEqual(new.folderPath, ["Finance Systems"])
        XCTAssertEqual(f.lines[new.lineIndex - 1], "- ★ [Wiki](https://en.wikipedia.org/wiki/Foo_(bar)) - a note")
    }

    func testAddCreatesNestedFolders() {
        var f = BookmarkFile(text: sample)
        f.add(Bookmark(title: "Deep", url: "https://deep.example"), to: ["Tools", "Infra", "AWS"])
        let deep = f.all.first { $0.title == "Deep" }!
        XCTAssertEqual(deep.folderPath, ["Tools", "Infra", "AWS"])
        XCTAssertTrue(f.lines.contains("### Infra"))
        XCTAssertTrue(f.lines.contains("#### AWS"))
        // Jira stays in Tools
        XCTAssertEqual(f.all.first { $0.title == "Jira" }!.folderPath, ["Tools"])
    }

    func testAddNestedFolderMidFile() {
        var f = BookmarkFile(text: sample)
        f.add(Bookmark(title: "Budget", url: "https://b.example"), to: ["Finance Systems", "Planning"])
        XCTAssertEqual(f.all.first { $0.title == "Budget" }!.folderPath, ["Finance Systems", "Planning"])
        XCTAssertEqual(f.all.first { $0.title == "Jira" }!.folderPath, ["Tools"])
        XCTAssertEqual(f.root.children.map(\.name), ["Finance Systems", "Tools"])
    }

    func testAddTopLevel() {
        var f = BookmarkFile(text: sample)
        f.add(Bookmark(title: "Root2", url: "https://r2.example"), to: [])
        XCTAssertEqual(f.root.bookmarks.map(\.title), ["Top level", "Root2"])
    }

    func testRemove() throws {
        var f = BookmarkFile(text: sample)
        try f.remove(f.all.first { $0.title == "Stripe" }!)
        XCTAssertNil(f.all.first { $0.title == "Stripe" })
        XCTAssertEqual(f.all.count, 6)
    }

    func testLocateAfterFileShifted() throws {
        let f = BookmarkFile(text: sample)
        let jira = f.all.first { $0.title == "Jira" }!
        var g = BookmarkFile(text: "- [Inserted](https://x.example)\n" + sample)
        XCTAssertEqual(g.locate(jira), jira.lineIndex + 1)
        try g.remove(jira)
        XCTAssertNil(g.all.first { $0.title == "Jira" })
    }

    func testStoreArchiveAndRestore() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("bookmarks.md")
        try sample.write(to: url, atomically: true, encoding: .utf8)
        let store = BookmarkStore(url: url)
        XCTAssertEqual(store.archiveURL.lastPathComponent, "bookmarks-archive.md")

        let looker = try store.load().all.first { $0.title == "Looker" }!
        try store.archive(looker)
        XCTAssertNil(try store.load().all.first { $0.title == "Looker" })
        let archived = store.loadArchive().all.first { $0.title == "Looker" }!
        XCTAssertEqual(archived.folderPath, ["Finance Systems", "Reporting"])
        XCTAssertEqual(archived.date, BookmarkFile.today())

        let netsuite = try store.load().all.first { $0.title == "NetSuite" }!
        try store.archive(netsuite)
        XCTAssertFalse(store.loadArchive().all.first { $0.title == "NetSuite" }!.favourite)

        try store.restore(archived)
        XCTAssertEqual(try store.load().all.first { $0.title == "Looker" }!.folderPath, ["Finance Systems", "Reporting"])
        XCTAssertNil(store.loadArchive().all.first { $0.title == "Looker" })
    }

    func testRecent() {
        let text = """
        ## A
        - [Old](https://o.example) · 2026-12-05
        - [Edge](https://e.example) · 2026-12-06
        - [Mid](https://m.example) · 2026-12-10
        - [Undated](https://u.example)
        ## B
        - [Today1](https://t1.example) · 2026-12-12
        - [Today2](https://t2.example) · 2026-12-12
        """
        let f = BookmarkFile(text: text)
        var c = DateComponents(); c.year = 2026; c.month = 12; c.day = 12; c.hour = 12
        let now = Calendar(identifier: .gregorian).date(from: c)!
        XCTAssertEqual(f.recent(days: 7, now: now).map(\.title), ["Today1", "Today2", "Mid", "Edge"])
    }

    func testTemplateParses() {
        let f = BookmarkFile(text: BookmarkStore.template)
        XCTAssertEqual(f.all.count, 1)
        XCTAssertTrue(f.all[0].favourite)
    }
}
