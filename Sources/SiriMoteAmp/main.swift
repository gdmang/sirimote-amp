import AppKit

setvbuf(stdout, nil, _IOLBF, 0) // log lines reach a redirected stdout immediately
let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory) // menu-bar app, no Dock icon
app.run()
