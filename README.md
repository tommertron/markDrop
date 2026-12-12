# markDrop

A tiny macOS menu bar app for bookmarks kept in **one plain Markdown file** (e.g. in an Obsidian vault on Google Drive). Humans, Obsidian and AI agents can all read and edit the file; markDrop just puts it in your menu bar.

## File format

```markdown
# Work Bookmarks

## Finance Systems
- ⭐️ [NetSuite](https://...) — prod · 2026-12-12
- [Stripe dashboard](https://...) · 2025-03-04

### Reporting
- [Looker](https://...) · 2026-11-30
```

- `##` headings are folders, `###` nests inside the folder above. `#` is the title (ignored).
- One bookmark per line: `- [Title](url)`, optional ` — note`, optional ` · YYYY-MM-DD`.
- The date = when the bookmark was **added or last changed** (never "last clicked").
- `⭐️` before the link = favourite (shown at the top of the menu). `⭐` and `★` are also accepted.
- Archive: `<name>-archive.md` next to the file, same format, date = archive date. Shown only under the Archive submenu.
- Anything else (prose, comments, code fences) is ignored and preserved byte-for-byte.

## Menu

Favourites · 🕐 Recent (added or changed in the last 7 days, newest first) · folders · top-level links · Add Bookmark… (⌘N, prefills a URL from the clipboard) · Edit in Obsidian (⌘E) · 🕸 Stale (undated or older than 12 months) · 🗄 Archive (with Restore) · Settings (file location, Open at Login, updates).

Each bookmark: click to open; hover for Copy URL, Copy as Markdown, Add/Remove ⭐️, Archive. Favouriting updates the date.

The menu is rebuilt from the file every time it opens, so outside edits appear immediately. Writes re-read the file first and touch only the affected line.

## Build & release

- `swift test` runs the parser and editor tests (`Sources/MarkDropCore`).
- `./build.sh` builds a universal binary, signs it with a Developer ID, notarizes it with an App Store Connect API key, and staples `dist/markDrop-<VERSION>.dmg`. Set the version in `build.sh`. Notarization settings go in a gitignored `release.env` (`NOTARY_KEY`, `NOTARY_KEY_ID`, `NOTARY_ISSUER`). To build for yourself without signing, `swift build -c release` is enough.
- `scripts/release-agent.sh` runs `build.sh` from a launchd agent in the GUI session, for build machines where the login keychain is locked to the shell.
- Published (alpha, unlisted) at https://coefficiencies.com/apps/markdrop/ with `latest.json` for the in-app update check.

## Alfred workflow

`dist/markDrop.alfredworkflow` (built by `build.sh` via `alfred/build_workflow.py`). Keyword `bm` searches title, site, note and folder; `bma` searches the archive. ⏎ opens, ⌘⏎ copies the URL, ⌥⏎ copies a Markdown link. It runs `markDrop.app/Contents/MacOS/markDrop --alfred [archive]`, which prints Script Filter JSON from the file chosen in the app, so the workflow has no settings. Needs markDrop 0.1.2+ (older builds have no `--alfred` and would launch the app; the script checks the version first).

## License

MIT. See [LICENSE](LICENSE).
