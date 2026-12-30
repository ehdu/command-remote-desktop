// Command Remote Desktop - Mac side: streams the screen in HEVC and receives mouse, keyboard and copied text.
// Only the start-up is here. Each part is in its own file.
import AppKit

#if !TESTING
if LaunchService.takeOver() { exit(0) }
LaunchService.trimLog()
#endif
let app = NSApplication.shared
#if TESTING
runTests()
#endif
let appDelegate = App()
app.delegate = appDelegate
app.setActivationPolicy(.accessory)
app.run()
