import AppKit
import MarkDropCore
import ServiceManagement

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem!
    private let menu = NSMenu()
    private let updates = UpdateChecker()

    private static let pathKey = "bookmarksFilePath"
    private static let staleDays = 365

    var store: BookmarkStore? {
        guard let p = UserDefaults.standard.string(forKey: Self.pathKey) else { return nil }
        return BookmarkStore(url: URL(fileURLWithPath: p))
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "bookmark.fill", accessibilityDescription: "markDrop")
        menu.autoenablesItems = false
        menu.delegate = self
        statusItem.menu = menu
        updates.scheduleSilentChecks()
    }

    // The file is small and local, so the whole menu is rebuilt from it every time it opens.
    // Edits from Obsidian, an agent or Drive sync show up on the next click; no watcher needed.
    func menuNeedsUpdate(_ menu: NSMenu) {
        guard menu === self.menu else { return }
        rebuild()
    }

    private func rebuild() {
        menu.removeAllItems()

        guard let store else {
            menu.addItem(disabled("Welcome to markDrop (alpha)"))
            menu.addItem(.separator())
            menu.addItem(action("Choose Bookmarks File…", #selector(chooseFile)))
            menu.addItem(action("Create New Bookmarks File…", #selector(createFile)))
            appendFooter()
            return
        }

        let file: BookmarkFile
        do { file = try store.load() } catch {
            menu.addItem(disabled("Can't read \(store.url.lastPathComponent)"))
            menu.addItem(disabled("Is it downloaded? In Google Drive, make it available offline."))
            menu.addItem(.separator())
            menu.addItem(action("Choose Bookmarks File…", #selector(chooseFile)))
            appendFooter()
            return
        }

        // Favourites
        menu.addItem(disabled("⭐️ Favourites"))
        if file.favourites.isEmpty {
            menu.addItem(disabled("    Add ⭐️ to a line to pin it here"))
        } else {
            for b in file.favourites { menu.addItem(bookmarkItem(b, archived: false)) }
        }
        menu.addItem(.separator())

        // Recent: anything added or changed in the last 7 days
        let recent = file.recent(days: 7)
        let recentSub = NSMenu(); recentSub.autoenablesItems = false
        if recent.isEmpty {
            recentSub.addItem(disabled("Nothing added or changed in the last 7 days"))
        } else {
            for b in recent {
                let item = bookmarkItem(b, archived: false)
                if let d = b.date { item.title = "\(d.suffix(5))   \(item.title)" }
                recentSub.addItem(item)
            }
        }
        menu.addItem(submenuItem("🕐 Recent" + (recent.isEmpty ? "" : " (\(recent.count))"), recentSub))
        menu.addItem(.separator())

        // Folders, then top-level bookmarks
        for folder in file.root.children { menu.addItem(folderItem(folder, archived: false)) }
        for b in file.root.bookmarks { menu.addItem(bookmarkItem(b, archived: false)) }
        if file.root.children.isEmpty && file.root.bookmarks.isEmpty {
            menu.addItem(disabled("No bookmarks yet"))
        }

        menu.addItem(.separator())
        let add = action("Add Bookmark…", #selector(addBookmark))
        add.keyEquivalent = "n"
        menu.addItem(add)
        let edit = action("Edit in Obsidian", #selector(editFile))
        edit.keyEquivalent = "e"
        menu.addItem(edit)

        // Stale + archive
        let cutoff = BookmarkFile.today(Date().addingTimeInterval(-Double(Self.staleDays) * 86400))
        let stale = file.all.filter { ($0.date ?? "0000") < cutoff }
        if !stale.isEmpty {
            let sub = NSMenu(); sub.autoenablesItems = false
            sub.addItem(disabled("Not added or changed in 12 months (or undated)"))
            sub.addItem(.separator())
            for b in stale.sorted(by: { ($0.date ?? "") < ($1.date ?? "") }) {
                let item = bookmarkItem(b, archived: false)
                item.title = "\(b.date ?? "no date")   \(item.title)"
                sub.addItem(item)
            }
            menu.addItem(submenuItem("🕸 Stale (\(stale.count))", sub))
        }

        let archive = store.loadArchive()
        let archSub = NSMenu(); archSub.autoenablesItems = false
        if archive.all.isEmpty {
            archSub.addItem(disabled("Nothing archived yet"))
        } else {
            for f in archive.root.children { archSub.addItem(folderItem(f, archived: true)) }
            for b in archive.root.bookmarks { archSub.addItem(bookmarkItem(b, archived: true)) }
        }
        archSub.addItem(.separator())
        archSub.addItem(action("Edit Archive in Obsidian", #selector(editArchive)))
        menu.addItem(submenuItem("🗄 Archive", archSub))

        appendFooter()
    }

    private func appendFooter() {
        menu.addItem(.separator())
        let settings = NSMenu(); settings.autoenablesItems = false
        if let store {
            settings.addItem(disabled(store.url.path.replacingOccurrences(of: NSHomeDirectory(), with: "~")))
            settings.addItem(action("Reveal in Finder", #selector(revealFile)))
            settings.addItem(.separator())
        }
        settings.addItem(action("Choose Bookmarks File…", #selector(chooseFile)))
        settings.addItem(action("Create New Bookmarks File…", #selector(createFile)))
        settings.addItem(.separator())
        let login = action("Open at Login", #selector(toggleLogin))
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        settings.addItem(login)
        settings.addItem(action("Check for Updates…", #selector(checkUpdates)))
        menu.addItem(submenuItem("Settings", settings))

        let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "dev"
        menu.addItem(disabled("markDrop \(v) — ALPHA"))
        menu.addItem(NSMenuItem(title: "Quit markDrop", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
    }

    // MARK: Item builders

    private func folderItem(_ f: Folder, archived: Bool) -> NSMenuItem {
        let sub = NSMenu(); sub.autoenablesItems = false
        for c in f.children { sub.addItem(folderItem(c, archived: archived)) }
        if !f.children.isEmpty && !f.bookmarks.isEmpty { sub.addItem(.separator()) }
        for b in f.bookmarks { sub.addItem(bookmarkItem(b, archived: archived)) }
        if f.children.isEmpty && f.bookmarks.isEmpty { sub.addItem(disabled("Empty")) }
        return submenuItem("📁 " + f.name, sub)
    }

    /// Clicking the title opens the link; hovering shows actions for it.
    private func bookmarkItem(_ b: Bookmark, archived: Bool) -> NSMenuItem {
        let title = String((b.favourite && !archived ? "⭐️ " : "") + b.title).prefix(70)
        let item = NSMenuItem(title: String(title), action: #selector(openBookmark(_:)), keyEquivalent: "")
        item.target = self
        item.representedObject = b
        var tip = [b.url]
        if let n = b.note { tip.append(n) }
        tip.append(b.date.map { (archived ? "Archived " : "Added/changed ") + $0 } ?? "No date")
        item.toolTip = tip.joined(separator: "\n")

        let sub = NSMenu(); sub.autoenablesItems = false
        sub.addItem(action("↗ Open", #selector(openBookmark(_:)), b))
        sub.addItem(action("⎘ Copy URL", #selector(copyURL(_:)), b))
        sub.addItem(action("[ ] Copy as Markdown", #selector(copyMarkdown(_:)), b))
        if let d = b.date { sub.addItem(disabled((archived ? "Archived " : "Dated ") + d)) }
        sub.addItem(.separator())
        if archived {
            sub.addItem(action("↩︎ Restore", #selector(restore(_:)), b))
        } else {
            sub.addItem(action(b.favourite ? "Remove ⭐️" : "Add ⭐️", #selector(toggleFavourite(_:)), b))
            sub.addItem(action("🗄 Archive", #selector(archive(_:)), b))
        }
        item.submenu = sub
        return item
    }

    private func action(_ title: String, _ sel: Selector, _ obj: Any? = nil) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: sel, keyEquivalent: "")
        i.target = self
        i.representedObject = obj
        return i
    }

    private func disabled(_ title: String) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        i.isEnabled = false
        return i
    }

    private func submenuItem(_ title: String, _ sub: NSMenu) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        i.submenu = sub
        return i
    }

    // MARK: Bookmark actions

    @objc private func openBookmark(_ s: NSMenuItem) {
        guard let b = s.representedObject as? Bookmark, let u = URL(string: b.url) else { return }
        NSWorkspace.shared.open(u)
    }

    @objc private func copyURL(_ s: NSMenuItem) {
        guard let b = s.representedObject as? Bookmark else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(b.url, forType: .string)
    }

    @objc private func copyMarkdown(_ s: NSMenuItem) {
        guard let b = s.representedObject as? Bookmark else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString("[\(b.title)](\(b.url))", forType: .string)
    }

    @objc private func toggleFavourite(_ s: NSMenuItem) {
        guard let b = s.representedObject as? Bookmark else { return }
        perform { try $0.setFavourite(b, !b.favourite) }
    }

    @objc private func archive(_ s: NSMenuItem) {
        guard let b = s.representedObject as? Bookmark else { return }
        perform { try $0.archive(b) }
    }

    @objc private func restore(_ s: NSMenuItem) {
        guard let b = s.representedObject as? Bookmark else { return }
        perform { try $0.restore(b) }
    }

    private func perform(_ op: (BookmarkStore) throws -> Void) {
        guard let store else { return }
        do { try op(store) } catch { showError(error.localizedDescription) }
    }

    @objc private func addBookmark() {
        guard let store, let file = try? store.load() else { return }
        AddBookmarkPanel.run(folders: file.folderPaths) { [weak self] result in
            guard let self else { return }
            Task { @MainActor in
                var title = result.title
                if title.isEmpty { title = await PageTitle.fetch(result.url) ?? URL(string: result.url)?.host ?? result.url }
                let b = Bookmark(title: title, url: result.url, note: result.note.isEmpty ? nil : result.note,
                                 favourite: result.favourite)
                self.perform { try $0.add(b, to: result.folder) }
            }
        }
    }

    // MARK: File actions

    @objc private func editFile() { if let s = store { openInObsidian(s.url) } }

    @objc private func editArchive() {
        guard let s = store else { return }
        if !FileManager.default.fileExists(atPath: s.archiveURL.path) {
            try? BookmarkStore.archiveTemplate.write(to: s.archiveURL, atomically: true, encoding: .utf8)
        }
        openInObsidian(s.archiveURL)
    }

    /// Opens in Obsidian when the file is inside a vault Obsidian knows; otherwise the default editor.
    private func openInObsidian(_ url: URL) {
        var c = URLComponents()
        c.scheme = "obsidian"; c.host = "open"
        c.queryItems = [URLQueryItem(name: "path", value: url.path)]
        if let o = c.url, NSWorkspace.shared.urlForApplication(toOpen: o) != nil, isInObsidianVault(url) {
            NSWorkspace.shared.open(o)
        } else {
            NSWorkspace.shared.open(url)
        }
    }

    private func isInObsidianVault(_ url: URL) -> Bool {
        var dir = url.deletingLastPathComponent()
        while dir.path != "/" {
            if FileManager.default.fileExists(atPath: dir.appendingPathComponent(".obsidian").path) { return true }
            dir = dir.deletingLastPathComponent()
        }
        return false
    }

    @objc private func revealFile() {
        if let s = store { NSWorkspace.shared.activateFileViewerSelecting([s.url]) }
    }

    @objc private func chooseFile() {
        NSApp.activate(ignoringOtherApps: true)
        let p = NSOpenPanel()
        p.title = "Choose your bookmarks Markdown file"
        p.allowedContentTypes = [.init(filenameExtension: "md")!, .plainText]
        p.canChooseDirectories = false
        if p.runModal() == .OK, let u = p.url {
            UserDefaults.standard.set(u.path, forKey: Self.pathKey)
        }
    }

    @objc private func createFile() {
        NSApp.activate(ignoringOtherApps: true)
        let p = NSSavePanel()
        p.title = "Create a bookmarks file (e.g. in your work vault on Google Drive)"
        p.nameFieldStringValue = "bookmarks.md"
        p.allowedContentTypes = [.init(filenameExtension: "md")!]
        guard p.runModal() == .OK, let u = p.url else { return }
        let s = BookmarkStore(url: u)
        do {
            try s.createIfMissing()
            UserDefaults.standard.set(u.path, forKey: Self.pathKey)
        } catch { showError(error.localizedDescription) }
    }

    @objc private func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() }
            else { try SMAppService.mainApp.register() }
        } catch { showError("Couldn't change Open at Login: \(error.localizedDescription)") }
    }

    @objc private func checkUpdates() { updates.check(silent: false) }

    private func showError(_ msg: String) {
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert()
        a.messageText = "markDrop"
        a.informativeText = msg
        a.alertStyle = .warning
        a.runModal()
    }
}
