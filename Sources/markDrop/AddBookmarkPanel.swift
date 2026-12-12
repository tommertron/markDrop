import AppKit

struct NewBookmark {
    var url: String
    var title: String
    var folder: [String]
    var note: String
    var favourite: Bool
}

/// A small modal form: URL (prefilled from the clipboard), title, folder, note, favourite.
@MainActor
enum AddBookmarkPanel {
    static let topLevel = "(top level)"
    static let lastFolderKey = "lastAddFolder"

    static func run(folders: [[String]], completion: @escaping (NewBookmark) -> Void) {
        NSApp.activate(ignoringOtherApps: true)

        let url = field(placeholder: "https://…", value: clipboardURL() ?? "")
        let title = field(placeholder: "Leave blank to use the page's title", value: "")
        let note = field(placeholder: "Optional", value: "")

        let folder = NSComboBox()
        folder.completes = true
        folder.addItem(withObjectValue: topLevel)
        for f in folders { folder.addItem(withObjectValue: f.joined(separator: " / ")) }
        folder.stringValue = UserDefaults.standard.string(forKey: lastFolderKey) ?? (folders.first?.joined(separator: " / ") ?? topLevel)
        folder.placeholderString = "Pick, or type a new one (Parent / Child)"

        let fav = NSButton(checkboxWithTitle: "⭐️ Favourite", target: nil, action: nil)

        let grid = NSGridView(views: [
            [label("URL"), url],
            [label("Title"), title],
            [label("Folder"), folder],
            [label("Note"), note],
            [NSGridCell.emptyContentView, fav],
        ])
        grid.rowSpacing = 8
        grid.column(at: 0).xPlacement = .trailing
        for v in [url, title, note, folder] as [NSView] {
            v.widthAnchor.constraint(equalToConstant: 340).isActive = true
        }
        grid.frame = NSRect(origin: .zero, size: grid.fittingSize)

        let alert = NSAlert()
        alert.messageText = "Add Bookmark"
        alert.informativeText = "Saved to your bookmarks file with today's date."
        alert.accessoryView = grid
        alert.addButton(withTitle: "Add")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = url.stringValue.isEmpty ? url : title

        guard alert.runModal() == .alertFirstButtonReturn else { return }
        var u = url.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !u.isEmpty else { return }
        if !u.contains("://") { u = "https://" + u }

        let folderText = folder.stringValue.trimmingCharacters(in: .whitespaces)
        UserDefaults.standard.set(folderText, forKey: lastFolderKey)
        let path = (folderText.isEmpty || folderText == topLevel) ? [] :
            folderText.components(separatedBy: "/").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }

        completion(NewBookmark(
            url: u,
            title: title.stringValue.trimmingCharacters(in: .whitespacesAndNewlines),
            folder: path,
            note: note.stringValue.trimmingCharacters(in: .whitespacesAndNewlines),
            favourite: fav.state == .on))
    }

    private static func field(placeholder: String, value: String) -> NSTextField {
        let f = NSTextField(string: value)
        f.placeholderString = placeholder
        return f
    }

    private static func label(_ s: String) -> NSTextField { NSTextField(labelWithString: s) }

    static func clipboardURL() -> String? {
        guard let text = NSPasteboard.general.string(forType: .string),
              let rx = try? NSRegularExpression(pattern: #"https?://\S+"#),
              let m = rx.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let r = Range(m.range, in: text) else { return nil }
        return String(text[r]).trimmingCharacters(in: CharacterSet(charactersIn: ".,;:!?)\"'"))
    }
}

enum PageTitle {
    static func fetch(_ urlString: String) async -> String? {
        guard let url = URL(string: urlString) else { return nil }
        var req = URLRequest(url: url, timeoutInterval: 5)
        req.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/605.1.15",
                     forHTTPHeaderField: "User-Agent")
        guard let (data, _) = try? await URLSession.shared.data(for: req) else { return nil }
        let html = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) ?? ""
        guard let rx = try? NSRegularExpression(pattern: #"<title[^>]*>([^<]+)</title>"#, options: .caseInsensitive),
              let m = rx.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
              let r = Range(m.range(at: 1), in: html) else { return nil }
        let t = String(html[r]).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return nil }
        // Decode the handful of entities that show up in titles.
        let entities = ["&amp;": "&", "&lt;": "<", "&gt;": ">", "&quot;": "\"", "&#39;": "'", "&#x27;": "'", "&nbsp;": " "]
        return entities.reduce(t) { $0.replacingOccurrences(of: $1.key, with: $1.value) }
    }
}

@MainActor
final class UpdateChecker {
    private let manifest = URL(string: "https://coefficiencies.com/apps/markdrop/latest.json")!
    private var timer: Timer?

    func scheduleSilentChecks() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 15) { [weak self] in self?.check(silent: true) }
        timer = Timer.scheduledTimer(withTimeInterval: 24 * 3600, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.check(silent: true) }
        }
    }

    func check(silent: Bool) {
        Task {
            let current = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.0.0"
            guard let (data, _) = try? await URLSession.shared.data(from: manifest),
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: String],
                  let latest = json["version"], let dl = json["download_url"], let dlURL = URL(string: dl) else {
                if !silent { alert("Couldn't check for updates.", "Are you online?") }
                return
            }
            let newer = latest.compare(current, options: .numeric) == .orderedDescending
            if !newer {
                if !silent { alert("You're up to date", "markDrop \(current) is the latest version.") }
                return
            }
            if silent && UserDefaults.standard.string(forKey: "lastNotifiedUpdate") == latest { return }
            UserDefaults.standard.set(latest, forKey: "lastNotifiedUpdate")
            NSApp.activate(ignoringOtherApps: true)
            let a = NSAlert()
            a.messageText = "Update Available"
            a.informativeText = "markDrop \(latest) is available (you have \(current))."
            a.addButton(withTitle: "Download")
            a.addButton(withTitle: "Later")
            if a.runModal() == .alertFirstButtonReturn { NSWorkspace.shared.open(dlURL) }
        }
    }

    private func alert(_ title: String, _ text: String) {
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert()
        a.messageText = title
        a.informativeText = text
        a.runModal()
    }
}
