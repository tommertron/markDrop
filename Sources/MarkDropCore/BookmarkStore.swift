import Foundation

/// Reads and writes the bookmarks file and its archive (`<name>-archive.md` next to it).
/// Every operation re-reads the file first, so edits made in Obsidian, by an agent or by
/// Google Drive sync are never overwritten with a stale copy.
public final class BookmarkStore {
    public let url: URL
    public var archiveURL: URL {
        let stem = url.deletingPathExtension().lastPathComponent
        return url.deletingLastPathComponent().appendingPathComponent("\(stem)-archive.md")
    }

    public init(url: URL) { self.url = url }

    public func load() throws -> BookmarkFile {
        BookmarkFile(text: try String(contentsOf: url, encoding: .utf8))
    }

    /// The archive is optional: a missing file is an empty archive.
    public func loadArchive() -> BookmarkFile {
        guard let t = try? String(contentsOf: archiveURL, encoding: .utf8) else {
            return BookmarkFile(text: Self.archiveTemplate)
        }
        return BookmarkFile(text: t)
    }

    func save(_ f: BookmarkFile, to u: URL) throws {
        try f.text.write(to: u, atomically: true, encoding: .utf8)
    }

    // MARK: Operations

    public func add(_ b: Bookmark, to path: [String]) throws {
        var f = try load()
        var nb = b
        nb.date = BookmarkFile.today()
        f.add(nb, to: path)
        try save(f, to: url)
    }

    public func setFavourite(_ b: Bookmark, _ on: Bool) throws {
        var f = try load()
        var u = b
        u.favourite = on
        u.date = BookmarkFile.today()
        try f.update(b, to: u)
        try save(f, to: url)
    }

    /// Move a bookmark to the archive file, under the same folder path, dated today, without its star.
    /// The archive is written before the line is removed, so a failure can duplicate but never lose it.
    public func archive(_ b: Bookmark) throws {
        var f = try load()
        guard f.locate(b) != nil else { throw EditError.lineNotFound(b.title) }
        var a = loadArchive()
        var moved = b
        moved.favourite = false
        moved.date = BookmarkFile.today()
        moved.rawLine = ""
        a.add(moved, to: b.folderPath)
        try save(a, to: archiveURL)
        try f.remove(b)
        try save(f, to: url)
    }

    /// Move a bookmark from the archive back to its folder in the main file.
    public func restore(_ b: Bookmark) throws {
        var a = loadArchive()
        guard a.locate(b) != nil else { throw EditError.lineNotFound(b.title) }
        var f = try load()
        var back = b
        back.date = BookmarkFile.today()
        back.rawLine = ""
        f.add(back, to: b.folderPath)
        try save(f, to: url)
        try a.remove(b)
        try save(a, to: archiveURL)
    }

    /// Write a starter file (only if nothing is there yet).
    public func createIfMissing() throws {
        guard !FileManager.default.fileExists(atPath: url.path) else { return }
        try Self.template.write(to: url, atomically: true, encoding: .utf8)
    }

    // MARK: Templates

    public static let formatNotes = """
    <!--
    markDrop bookmarks file. Plain Markdown: edit it anywhere (Obsidian, any editor, an AI agent).
    - "## Folder" headings are folders; "### Sub-folder" nests inside the folder above it.
    - One bookmark per line:  - [Title](https://example.com) — optional note · 2026-12-12
    - Put ⭐️ before the link to make it a favourite (shown at the top of the menu).
    - The date at the end is when the bookmark was added or last changed. Update it when you edit a line.
    - To archive a bookmark, move its line to the matching folder in the -archive.md file next to
      this one and set the date to the day you archived it. markDrop's menu hides archived links.
    - Lines that aren't bookmarks or headings (like this comment) are ignored and left alone.
    -->
    """

    public static var template: String {
        let d = BookmarkFile.today()
        return """
        # Work Bookmarks

        \(formatNotes)

        ## Getting started
        - ⭐️ [markDrop](https://coefficiencies.com/apps/markdrop/) — what this app is · \(d)

        """
    }

    public static let archiveTemplate = """
    # Archived Bookmarks

    <!-- Bookmarks moved out of the main file by markDrop or by hand. Same format; the date is when it was archived. -->

    """
}
