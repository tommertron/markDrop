import Foundation
import MarkDropCore

/// `markDrop --alfred [archive]` prints Alfred Script Filter JSON for every bookmark and exits.
/// Alfred does the filtering (the workflow has "Alfred filters results" on), using each item's `match`.
enum AlfredOutput {
    static func run(archive: Bool) -> Never {
        var items: [[String: Any]] = []
        if let p = UserDefaults.standard.string(forKey: "bookmarksFilePath") {
            let store = BookmarkStore(url: URL(fileURLWithPath: p))
            let file: BookmarkFile? = archive ? store.loadArchive() : (try? store.load())
            if let file {
                let ordered = archive ? file.all : file.favourites + file.all.filter { !$0.favourite }
                items = ordered.map { item($0, archived: archive) }
                if items.isEmpty { items = [message(archive ? "The archive is empty" : "No bookmarks yet", "")] }
            } else {
                items = [message("Can't read \(store.url.lastPathComponent)", "Is it downloaded? In Google Drive, make it available offline.")]
            }
        } else {
            items = [message("markDrop has no bookmarks file yet", "Open markDrop from the menu bar and choose or create one.")]
        }
        let out: [String: Any] = ["items": items]
        let data = (try? JSONSerialization.data(withJSONObject: out, options: [.withoutEscapingSlashes])) ?? Data("{\"items\":[]}".utf8)
        FileHandle.standardOutput.write(data)
        exit(0)
    }

    static func item(_ b: Bookmark, archived: Bool) -> [String: Any] {
        var sub: [String] = []
        sub.append(b.folderPath.isEmpty ? "Top level" : b.folderPath.joined(separator: " / "))
        if let n = b.note { sub.append(n) }
        if let d = b.date { sub.append((archived ? "archived " : "") + d) }
        let host = URL(string: b.url)?.host ?? ""
        let markdown = "[\(b.title)](\(b.url))"
        return [
            "uid": (archived ? "archive:" : "") + b.url,
            "title": (b.favourite && !archived ? "⭐️ " : "") + b.title,
            "subtitle": sub.joined(separator: " · "),
            "arg": b.url,
            "match": ([b.title, host, b.note ?? ""] + b.folderPath).joined(separator: " "),
            "quicklookurl": b.url,
            "text": ["copy": b.url, "largetype": b.title + "\n" + b.url],
            "mods": [
                "cmd": ["arg": b.url, "subtitle": "Copy URL"],
                "alt": ["arg": markdown, "subtitle": "Copy as Markdown"],
            ],
        ]
    }

    static func message(_ title: String, _ subtitle: String) -> [String: Any] {
        ["title": title, "subtitle": subtitle, "valid": false]
    }
}
