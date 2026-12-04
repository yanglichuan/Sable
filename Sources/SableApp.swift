import AppKit
import SwiftUI

@main
struct SableApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        WindowGroup {
            RootView(app: .shared)
                .frame(minWidth: 960, minHeight: 620)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1280, height: 820)
        .commands {
            SableCommands()
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) {
        NSApp.appearance = NSAppearance(named: .darkAqua)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        Task { @MainActor in
            AppState.shared.bootstrap()
        }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        let urls = urls
        Task { @MainActor in
            AppState.shared.openExternal(urls)
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            for window in sender.windows {
                window.makeKeyAndOrderFront(nil)
            }
        }
        return true
    }

    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        let paths: [String] = MainActor.assumeIsolated {
            Array(AppState.shared.recentPaths.filter { FileManager.default.fileExists(atPath: $0) }.prefix(6))
        }
        let menu = NSMenu()
        if paths.isEmpty {
            let item = NSMenuItem(title: "还没有打开过文件夹", action: nil, keyEquivalent: "")
            item.isEnabled = false
            menu.addItem(item)
            return menu
        }
        for path in paths {
            let item = NSMenuItem(
                title: URL(fileURLWithPath: path).lastPathComponent,
                action: #selector(openRecent(_:)),
                keyEquivalent: ""
            )
            item.representedObject = path
            item.target = self
            menu.addItem(item)
        }
        return menu
    }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
        true
    }

    @objc func openRecent(_ sender: NSMenuItem) {
        guard let path = sender.representedObject as? String else { return }
        Task { @MainActor in
            AppState.shared.openFolder(URL(fileURLWithPath: path))
        }
    }
}

struct SableCommands: Commands {
    var body: some Commands {
        CommandGroup(replacing: .appInfo) {
            Button("关于 Sable") {
                AppState.shared.showAbout = true
            }
        }
        CommandGroup(replacing: .newItem) {
            Button("打开文件夹…") {
                AppState.shared.chooseFolder()
            }
            .keyboardShortcut("o")
            Button("重新读取") {
                Task { await AppState.shared.scan() }
            }
            .keyboardShortcut("r", modifiers: [.command, .shift])
            Button("复制文件夹路径") {
                AppState.shared.copyFolderPath()
            }
            Divider()
            Button("在访达中显示") {
                AppState.shared.reveal()
            }
            .keyboardShortcut("r")
            Button("用默认应用打开") {
                AppState.shared.openDefault()
            }
            .keyboardShortcut("o", modifiers: [.command, .shift])
        }
        CommandGroup(replacing: .pasteboard) {
            Button("剪切") {
                NSApp.sendAction(#selector(NSText.cut(_:)), to: nil, from: nil)
            }
            .keyboardShortcut("x")
            Button("复制文件") {
                AppState.shared.smartCopy()
            }
            .keyboardShortcut("c")
            Button("复制路径") {
                AppState.shared.copyPaths()
            }
            .keyboardShortcut("c", modifiers: [.command, .shift])
            Button("复制相对路径") {
                AppState.shared.copyRelative()
            }
            .keyboardShortcut("c", modifiers: [.command, .shift, .option])
            Button("复制终端路径") {
                AppState.shared.copyShell()
            }
            Button("复制文件名") {
                AppState.shared.copyNames()
            }
            Button("复制图片") {
                AppState.shared.copyImages()
            }
            .keyboardShortcut("c", modifiers: [.command, .option])
            Button("复制信息") {
                AppState.shared.copyInfo()
            }
            .keyboardShortcut("c", modifiers: [.command, .control])
            Divider()
            Button("粘贴") {
                NSApp.sendAction(#selector(NSText.paste(_:)), to: nil, from: nil)
            }
            .keyboardShortcut("v")
            Divider()
            Button("全选") {
                AppState.shared.smartSelectAll()
            }
            .keyboardShortcut("a")
        }
        CommandMenu("显示") {
            Button("搜索") {
                AppState.shared.requestSearch()
            }
            .keyboardShortcut("f")
            Button("显示简介") {
                AppState.shared.toggleInspector()
            }
            .keyboardShortcut("i", modifiers: [.command, .option])
            Button("收藏") {
                AppState.shared.toggleFavorite()
            }
            .keyboardShortcut("d", modifiers: [.command, .shift])
            Divider()
            Button("幻灯片") {
                let app = AppState.shared
                guard app.viewerID != nil else { return }
                app.setSlideshow(!app.slideshow)
            }
            .keyboardShortcut("f", modifiers: [.command, .shift])
        }
        CommandGroup(replacing: .help) {
            Button("快捷键") {
                AppState.shared.showHelp = true
            }
            .keyboardShortcut("/", modifiers: [.command, .shift])
        }
    }
}
