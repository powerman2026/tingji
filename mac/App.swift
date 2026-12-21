import SwiftUI
import AVFoundation

@MainActor final class Delegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let store = Store()
    var window: NSWindow!
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        let menu = NSMenu()
        let item = NSMenuItem()
        menu.addItem(item)
        let appMenu = NSMenu()
        item.submenu = appMenu
        appMenu.addItem(withTitle: "退出听记", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let e = NSMenuItem()
        menu.addItem(e)
        let edits = NSMenu(title: "编辑")
        e.submenu = edits
        for (label, cmd, key) in [("撤销", "undo:", "z"), ("剪切", "cut:", "x"), ("复制", "copy:", "c"), ("粘贴", "paste:", "v"), ("全选", "selectAll:", "a")] { edits.addItem(withTitle: label, action: Selector(cmd), keyEquivalent: key) }
        NSApp.mainMenu = menu
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1080, height: 710), styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.title = "听记"
        window.appearance = NSAppearance(named: .aqua)
        window.contentView = NSHostingView(rootView: MainView(s: store))
        window.minSize = NSSize(width: 900, height: 630)
        window.center(); window.delegate = self
        window.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true)
        #if TEST_UI
            Task { await runAcceptance(store, window) }
        #endif
    }
    func windowShouldClose(_ sender: NSWindow) -> Bool { allowExit() }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply { allowExit() ? .terminateNow : .terminateCancel }
    func allowExit() -> Bool {
        if store.busy { store.alert = "请先结束录音或等待处理完成。"; return false }
        return true
    }
}
@main struct App {
    @MainActor static func main() {
        let app = NSApplication.shared
        let delegate = Delegate()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}
