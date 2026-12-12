import AppKit

// Command-line mode for the Alfred workflow: no UI, print JSON, exit.
if let i = CommandLine.arguments.firstIndex(of: "--alfred") {
    let rest = CommandLine.arguments.dropFirst(i + 1)
    AlfredOutput.run(archive: rest.first == "archive")
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory) // menu bar only, no Dock icon

MainActor.assumeIsolated {
    let delegate = AppDelegate()
    app.delegate = delegate
}

app.run()
