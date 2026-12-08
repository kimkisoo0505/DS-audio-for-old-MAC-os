import Cocoa

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var loginWindowController: LoginWindowController?
    private var mainWindowController: MainWindowController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupMainMenu()
        showLogin()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        return true
    }

    private func showLogin() {
        mainWindowController?.close()
        mainWindowController = nil

        let login = LoginWindowController()
        login.onLoginSuccess = { [weak self] in
            self?.showMain()
        }
        loginWindowController = login
        login.showWindow(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func showMain() {
        loginWindowController?.close()
        loginWindowController = nil

        let main = MainWindowController()
        main.onLogout = { [weak self] in
            self?.showLogin()
        }
        mainWindowController = main
        main.showWindow(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func setupMainMenu() {
        let mainMenu = NSMenu()

        // App Menu
        let appMenuItem = NSMenuItem()
        mainMenu.addItem(appMenuItem)
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "DS audio 정보", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(NSMenuItem.separator())
        appMenu.addItem(withTitle: "DS audio 종료", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appMenuItem.submenu = appMenu

        // Edit Menu (enables Cmd+C/V/X/A in text fields!)
        let editMenuItem = NSMenuItem()
        mainMenu.addItem(editMenuItem)
        let editMenu = NSMenu(title: "편집")
        editMenu.addItem(withTitle: "실행 취소", action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: "오려두기", action: Selector(("cut:")), keyEquivalent: "x")
        editMenu.addItem(withTitle: "복사", action: Selector(("copy:")), keyEquivalent: "c")
        editMenu.addItem(withTitle: "붙여넣기", action: Selector(("paste:")), keyEquivalent: "v")
        editMenu.addItem(withTitle: "모두 선택", action: Selector(("selectAll:")), keyEquivalent: "a")
        editMenuItem.submenu = editMenu

        // Playback Menu
        let playMenuItem = NSMenuItem()
        mainMenu.addItem(playMenuItem)
        let playMenu = NSMenu(title: "재생")
        playMenu.addItem(withTitle: "재생/일시정지", action: #selector(togglePlayPauseMenu), keyEquivalent: " ")
        playMenu.addItem(withTitle: "다음 곡", action: #selector(nextTrackMenu), keyEquivalent: "\u{F703}")
        playMenu.addItem(withTitle: "이전 곡", action: #selector(prevTrackMenu), keyEquivalent: "\u{F702}")
        playMenuItem.submenu = playMenu

        // Window Menu
        let windowMenuItem = NSMenuItem()
        mainMenu.addItem(windowMenuItem)
        let windowMenu = NSMenu(title: "윈도우")
        windowMenu.addItem(withTitle: "최소화", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowMenu.addItem(withTitle: "닫기", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        windowMenuItem.submenu = windowMenu

        NSApp.mainMenu = mainMenu
    }

    @objc private func togglePlayPauseMenu() {
        AudioPlayerManager.shared.togglePlayPause()
    }

    @objc private func nextTrackMenu() {
        AudioPlayerManager.shared.next()
    }

    @objc private func prevTrackMenu() {
        AudioPlayerManager.shared.previous()
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
