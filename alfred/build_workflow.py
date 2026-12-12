"""Builds dist/markDrop.alfredworkflow: keyword `bm` searches bookmarks, `bma` searches the archive.
Enter opens, ⌘-Enter copies the URL, ⌥-Enter copies a Markdown link. Data comes from the markDrop app
(`markDrop --alfred`), which reads the file you picked in its menu, so the workflow has no settings."""
import plistlib, shutil, subprocess, sys, uuid, zipfile
from pathlib import Path

root = Path(__file__).resolve().parent.parent
version = sys.argv[1] if len(sys.argv) > 1 else "0.0.0"
out = root / "dist" / "markDrop.alfredworkflow"
stage = root / "dist" / "alfred-stage"
shutil.rmtree(stage, ignore_errors=True); stage.mkdir(parents=True)

SCRIPT = r'''APP="/Applications/markDrop.app"
if [ ! -x "$APP/Contents/MacOS/markDrop" ]; then
  APP="$(mdfind "kMDItemCFBundleIdentifier == 'com.tomrobertson.markdrop'" | head -n 1)"
fi
if [ -z "$APP" ] || [ ! -x "$APP/Contents/MacOS/markDrop" ]; then
  echo '{"items":[{"title":"markDrop isn'"'"'t installed","subtitle":"Install it from coefficiencies.com/apps/markdrop","valid":false}]}'
  exit 0
fi
# Versions before 0.1.2 have no --alfred mode and would just start the menu bar app.
V="$(defaults read "$APP/Contents/Info" CFBundleShortVersionString 2>/dev/null)"
if ! echo "$V" | awk -F. '{ exit !(($1*10000 + $2*100 + $3) >= 102) }'; then
  echo '{"items":[{"title":"markDrop '"$V"' is too old for this workflow","subtitle":"Update markDrop to 0.1.2 or later (menu ▸ Settings ▸ Check for Updates)","valid":false}]}'
  exit 0
fi
"$APP/Contents/MacOS/markDrop" --alfred %s'''

def uid(): return str(uuid.uuid4()).upper()

def script_filter(keyword, title, sub, mode):
    return {"type": "alfred.workflow.input.scriptfilter", "uid": uid(), "version": 3, "config": {
        "keyword": keyword, "title": title, "subtext": sub, "withspace": True,
        "argumenttype": 1, "argumenttreatemptyqueryasnil": True,
        "alfredfiltersresults": True, "alfredfiltersresultsmatchmode": 0,
        "queuedelaycustom": 3, "queuedelayimmediatelyinitially": True, "queuedelaymode": 0, "queuemode": 1,
        "runningsubtext": "Loading bookmarks…", "escaping": 102, "scriptargtype": 1,
        "type": 0, "script": SCRIPT % mode, "scriptfile": "",
    }}

sf_main = script_filter("bm", "Search work bookmarks", "markDrop · ⏎ open · ⌘⏎ copy URL · ⌥⏎ copy Markdown", "")
sf_arch = script_filter("bma", "Search archived bookmarks", "markDrop archive", "archive")
open_url = {"type": "alfred.workflow.action.openurl", "uid": uid(), "version": 1,
            "config": {"browser": "", "skipqueryencode": True, "skipvarencode": False, "spaces": "", "url": "{query}"}}
copy = {"type": "alfred.workflow.output.clipboard", "uid": uid(), "version": 3,
        "config": {"autopaste": False, "clipboardtext": "{query}", "ignoredynamicplaceholders": False, "transient": False}}

def link(dest, mods=0, sub=""):
    return {"destinationuid": dest["uid"], "modifiers": mods, "modifiersubtext": sub, "vitoclose": False}

CMD, ALT = 1048576, 524288
connections = {}
for sf in (sf_main, sf_arch):
    connections[sf["uid"]] = [link(open_url), link(copy, CMD, "Copy URL"), link(copy, ALT, "Copy as Markdown")]

objects = [sf_main, sf_arch, open_url, copy]
ui = {o["uid"]: {"xpos": x, "ypos": y} for o, (x, y) in zip(objects, [(50, 50), (50, 200), (300, 50), (300, 200)])}

info = {
    "bundleid": "com.tomrobertson.markdrop.alfred",
    "name": "markDrop",
    "createdby": "Tom Robertson",
    "description": "Search your markDrop Markdown bookmarks",
    "version": version,
    "webaddress": "https://coefficiencies.com/apps/markdrop/",
    "readme": "Type `bm` and a few letters to search your markDrop bookmarks (title, site, note, folder). "
              "⏎ opens, ⌘⏎ copies the URL, ⌥⏎ copies a Markdown link. `bma` searches the archive.\n\n"
              "Needs the markDrop app with a bookmarks file chosen in its menu.",
    "category": "Productivity",
    "objects": objects, "connections": connections, "uidata": ui,
    "variablesdontexport": [], "disabled": False,
}
with open(stage / "info.plist", "wb") as f: plistlib.dump(info, f)
subprocess.run(["sips", "-z", "256", "256", str(root / "markDrop.png"), "--out", str(stage / "icon.png")],
               check=True, capture_output=True)
out.unlink(missing_ok=True)
with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as z:
    for p in stage.iterdir(): z.write(p, p.name)
print(out)
