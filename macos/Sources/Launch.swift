import AppKit

@MainActor private final class WhaleStartup: NSObject, NSApplicationDelegate {
    private var host: LifeHost?
    private var reopenRequested = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        Task {
            let host = await LifeHost.loaded()
            if CommandLine.arguments.contains("--use-free-mandarin") {host.useEdgeSpeech()}
            if CommandLine.arguments.contains("--use-local-mandarin") {host.useOfflineSpeech()}
            self.host = host
            NSApp.delegate = host
            host.applicationDidFinishLaunching(notification)
            if reopenRequested { host.open() }
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if !CommandLine.arguments.contains("--background") || sender.isActive { reopenRequested = true }
        return false
    }
}

@main struct WhaleLauncher {
    @MainActor static func main() {
        let application = NSApplication.shared
        let startup = WhaleStartup()
        application.delegate = startup
        application.setActivationPolicy(.regular)
        application.mainMenu = makeMainMenu(for: application)
        withExtendedLifetime(startup) { application.run() }
    }

    @MainActor private static func makeMainMenu(for application: NSApplication) -> NSMenu {
        let main = NSMenu()
        let app = NSMenu(title: L("鲸鲸有条"))
        app.addItem(withTitle: L("隐藏鲸鲸有条"), action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        app.addItem(withTitle: L("退出鲸鲸有条"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")

        let edit = NSMenu(title: L("编辑"))
        edit.addItem(withTitle: L("撤销"), action: NSSelectorFromString("undo:"), keyEquivalent: "z")
        let redo = edit.addItem(withTitle: L("重做"), action: NSSelectorFromString("redo:"), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        edit.addItem(.separator())
        edit.addItem(withTitle: L("剪切"), action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: L("复制"), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: L("粘贴"), action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: L("全选"), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")

        let windows = NSMenu(title: L("窗口"))
        windows.addItem(withTitle: L("关闭窗口"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        windows.addItem(withTitle: L("最小化"), action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        for menu in [app, edit, windows] {
            let item = NSMenuItem(title: menu.title, action: nil, keyEquivalent: "")
            item.submenu = menu
            main.addItem(item)
        }
        application.windowsMenu = windows
        return main
    }
}
