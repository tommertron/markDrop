import Foundation

/// One bookmark line:  `- ⭐️ [Title](https://url) — note · 2026-12-12`
public struct Bookmark: Equatable {
    public var title: String
    public var url: String
    public var note: String?
    /// When the bookmark was added or last changed ("YYYY-MM-DD"). Nil if the line has none.
    public var date: String?
    public var favourite: Bool
    /// Folder names from the top level down. Empty = top level (above the first `##`).
    public var folderPath: [String]
    /// Index into `BookmarkFile.lines`, and the exact text it had when parsed.
    public var lineIndex: Int
    public var rawLine: String

    public init(title: String, url: String, note: String? = nil, date: String? = nil,
                favourite: Bool = false, folderPath: [String] = [], lineIndex: Int = -1, rawLine: String = "") {
        self.title = title; self.url = url; self.note = note; self.date = date
        self.favourite = favourite; self.folderPath = folderPath
        self.lineIndex = lineIndex; self.rawLine = rawLine
    }

    /// The line as markDrop writes it. Leading indentation is kept from the original line.
    public func formatted() -> String {
        let indent = String(rawLine.prefix(while: { $0 == " " || $0 == "\t" }))
        var s = indent + "- "
        if favourite { s += BookmarkFile.star + " " }
        let safeTitle = title.replacingOccurrences(of: "[", with: "(").replacingOccurrences(of: "]", with: ")")
        s += "[\(safeTitle)](\(url))"
        if let note, !note.isEmpty { s += " — \(note)" }
        if let date { s += " · \(date)" }
        return s
    }
}

public struct Folder: Equatable {
    public var name: String
    public var path: [String]
    public var level: Int          // heading level: 2 for ##, 3 for ###…
    public var headingLine: Int
    public var bookmarks: [Bookmark] = []
    public var children: [Folder] = []
}

/// A parsed bookmarks file. Lines markDrop doesn't understand are left exactly as they are.
public struct BookmarkFile {
    public static let star = "⭐️"   // U+2B50 U+FE0F; we also accept bare ⭐ and ★ when reading
    public var lines: [String]
    public private(set) var root: Folder
    /// Every bookmark in file order.
    public private(set) var all: [Bookmark]
    /// Every folder heading in file order (not the root).
    public private(set) var headings: [Folder]

    public init(text: String) {
        var ls = text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        if ls.last == "" { ls.removeLast() }
        lines = ls
        root = Folder(name: "", path: [], level: 1, headingLine: -1)
        all = []; headings = []
        reparse()
    }

    public var text: String { lines.joined(separator: "\n") + "\n" }

    public var favourites: [Bookmark] { all.filter(\.favourite) }

    /// Bookmarks added or changed in the last `days` days (today counts), newest first.
    public func recent(days: Int = 7, now: Date = Date()) -> [Bookmark] {
        let cutoff = Self.today(now.addingTimeInterval(-Double(days - 1) * 86400))
        return all.filter { ($0.date ?? "") >= cutoff }
            .enumerated()
            .sorted { ($0.element.date!, $1.offset) > ($1.element.date!, $0.offset) } // newest date first, file order within a day
            .map(\.element)
    }

    // MARK: Parsing

    private static let headingRx = try! NSRegularExpression(pattern: #"^(#{1,6})\s+(.+?)\s*#*\s*$"#)
    private static let itemRx = try! NSRegularExpression(
        pattern: #"^\s*[-*+]\s+(?:(⭐️|⭐|★)\s*)?\[([^\]]*)\]\((\S+)\)(?=\s|$)(.*)$"#)
    private static let dateRx = try! NSRegularExpression(pattern: #"\s*·\s*(\d{4}-\d{2}-\d{2})\s*$"#)

    public mutating func reparse() {
        var flat: [Folder] = []        // headings in order
        var rootBookmarks: [Bookmark] = []
        var allBookmarks: [Bookmark] = []
        var stack: [Folder] = []       // current heading path (level, name)
        var inComment = false, inFence = false

        for (i, line) in lines.enumerated() {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if inComment { if trimmed.contains("-->") { inComment = false }; continue }
            if trimmed.hasPrefix("<!--") { if !trimmed.contains("-->") { inComment = true }; continue }
            if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") { inFence.toggle(); continue }
            if inFence { continue }

            if let (level, name) = Self.heading(line) {
                if level == 1 { continue } // document title, not a folder
                while let last = stack.last, last.level >= level { stack.removeLast() }
                let path = stack.map(\.name) + [name]
                let f = Folder(name: name, path: path, level: level, headingLine: i)
                stack.append(f)
                flat.append(f)
                continue
            }

            if var b = Self.parseItem(line) {
                b.folderPath = stack.map(\.name)
                b.lineIndex = i
                b.rawLine = line
                allBookmarks.append(b)
                if stack.isEmpty { rootBookmarks.append(b) }
                else { flat[flat.count - 1].bookmarks.append(b) }
            }
        }

        headings = flat
        all = allBookmarks
        var r = Folder(name: "", path: [], level: 1, headingLine: -1)
        r.bookmarks = rootBookmarks
        r.children = Self.tree(flat)
        root = r
    }

    static func heading(_ line: String) -> (Int, String)? {
        let ns = line as NSString
        guard let m = headingRx.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)) else { return nil }
        return (ns.substring(with: m.range(at: 1)).count, ns.substring(with: m.range(at: 2)))
    }

    public static func parseItem(_ line: String) -> Bookmark? {
        let ns = line as NSString
        guard let m = itemRx.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)) else { return nil }
        let fav = m.range(at: 1).location != NSNotFound
        let title = ns.substring(with: m.range(at: 2)).trimmingCharacters(in: .whitespaces)
        let url = ns.substring(with: m.range(at: 3))
        var rest = ns.substring(with: m.range(at: 4))
        var date: String?
        let rns = rest as NSString
        if let dm = dateRx.firstMatch(in: rest, range: NSRange(location: 0, length: rns.length)) {
            date = rns.substring(with: dm.range(at: 1))
            rest = rns.substring(to: dm.range.location)
        }
        var note = rest.trimmingCharacters(in: .whitespaces)
        for sep in ["—", "–", "-", ":"] where note.hasPrefix(sep) {
            note = String(note.dropFirst(sep.count)).trimmingCharacters(in: .whitespaces)
            break
        }
        return Bookmark(title: title.isEmpty ? url : title, url: url,
                        note: note.isEmpty ? nil : note, date: date, favourite: fav)
    }

    /// Nest a flat list of headings by level.
    static func tree(_ flat: [Folder]) -> [Folder] {
        var idx = 0
        func build(parentLevel: Int) -> [Folder] {
            var out: [Folder] = []
            while idx < flat.count, flat[idx].level > parentLevel {
                var f = flat[idx]; idx += 1
                f.children = build(parentLevel: f.level)
                out.append(f)
            }
            return out
        }
        return build(parentLevel: 1)
    }

    // MARK: Lookups

    public var folderPaths: [[String]] { headings.map(\.path) }

    func heading(for path: [String]) -> Folder? { headings.first { $0.path == path } }

    /// Line range holding a folder's own bookmarks: from the line after its heading up to the next heading.
    func directRange(of path: [String]) -> Range<Int>? {
        let start: Int
        if path.isEmpty { start = 0 }
        else if let h = heading(for: path) { start = h.headingLine + 1 }
        else { return nil }
        let next = headings.first { $0.headingLine >= start }?.headingLine ?? lines.count
        return start..<next
    }

    /// End (exclusive) of a folder's whole subtree: the next heading at the same or a higher level.
    func subtreeEnd(of path: [String]) -> Int {
        guard let h = heading(for: path) else { return lines.count }
        return headings.first { $0.headingLine > h.headingLine && $0.level <= h.level }?.headingLine ?? lines.count
    }

    /// Find the current index of a bookmark's line. Survives other edits to the file as long
    /// as the line itself is unchanged.
    public func locate(_ b: Bookmark) -> Int? {
        if b.lineIndex >= 0, b.lineIndex < lines.count, lines[b.lineIndex] == b.rawLine { return b.lineIndex }
        return lines.firstIndex(of: b.rawLine)
    }
}

public enum EditError: Error, LocalizedError {
    case lineNotFound(String)
    public var errorDescription: String? {
        switch self {
        case .lineNotFound(let t):
            return "Couldn't find \"\(t)\" in the file. It may have been edited elsewhere; try again."
        }
    }
}

// MARK: - Editing

extension BookmarkFile {
    public static func today(_ now: Date = Date()) -> String {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: now)
    }

    /// Replace a bookmark's line with a new version of it.
    public mutating func update(_ original: Bookmark, to updated: Bookmark) throws {
        guard let i = locate(original) else { throw EditError.lineNotFound(original.title) }
        var u = updated
        u.rawLine = original.rawLine
        lines[i] = u.formatted()
        reparse()
    }

    public mutating func remove(_ b: Bookmark) throws {
        guard let i = locate(b) else { throw EditError.lineNotFound(b.title) }
        lines.remove(at: i)
        reparse()
    }

    /// Add a bookmark at the end of a folder's own items, creating the folder (and parents) if needed.
    public mutating func add(_ b: Bookmark, to path: [String]) {
        ensureFolder(path)
        guard let range = directRange(of: path) else { return }
        var line = b
        line.rawLine = ""
        let text = line.formatted()
        if let last = all.last(where: { range.contains($0.lineIndex) && $0.folderPath == path }) {
            lines.insert(text, at: last.lineIndex + 1)
        } else if path.isEmpty {
            // Top level with no items yet: just above the first folder, with a blank line between.
            let at = range.upperBound
            if at < lines.count { lines.insert(contentsOf: [text, ""], at: at) }
            else {
                if let l = lines.last, !l.trimmingCharacters(in: .whitespaces).isEmpty { lines.append("") }
                lines.append(text)
            }
        } else {
            lines.insert(text, at: range.lowerBound) // straight under the heading
        }
        reparse()
    }

    /// Create any missing headings along `path`.
    public mutating func ensureFolder(_ path: [String]) {
        guard !path.isEmpty else { return }
        for depth in 1...path.count {
            let sub = Array(path.prefix(depth))
            if heading(for: sub) != nil { continue }
            let parent = Array(sub.dropLast())
            let at = parent.isEmpty ? lines.count : subtreeEnd(of: parent)
            let level = min(depth + 1, 6)
            var insert: [String] = []
            if at > 0, !lines[at - 1].trimmingCharacters(in: .whitespaces).isEmpty { insert.append("") }
            insert.append(String(repeating: "#", count: level) + " " + sub.last!)
            if at < lines.count { insert.append("") }
            lines.insert(contentsOf: insert, at: at)
            reparse()
        }
    }
}
