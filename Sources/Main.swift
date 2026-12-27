import AppKit
import SwiftUI

@MainActor final class Controller: NSObject, NSApplicationDelegate, NSMenuDelegate, NSWindowDelegate
{
  var handingOff = false
  let model = Model()
  var mainWindow: NSWindow!, status: NSStatusItem!
  func applicationDidFinishLaunching(_ notification: Notification) {
    NSApp.setActivationPolicy(.regular)
    configureMenus()
    // A manual Finder launch and a click in the menu take the same path.
    for helper in NSRunningApplication.runningApplications(
      withBundleIdentifier: "io.github.hun8902.CoolTarae.Menu")
    where helper.bundleURL?.standardizedFileURL == menuApp.standardizedFileURL {
      helper.terminate()
    }
    let size = NSScreen.main?.visibleFrame.size ?? NSSize(width: 1440, height: 900)
    let rect = NSRect(
      x: 0, y: 0, width: min(size.width - 25, 922), height: min(size.height - 24, 704))
    let window = NSWindow(
      contentRect: rect,
      styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
      backing: .buffered, defer: false)
    mainWindow = window
    window.isReleasedWhenClosed = false
    window.delegate = self
    window.title = "CoolTarae"
    window.titlebarAppearsTransparent = true
    window.titleVisibility = .hidden
    window.titlebarSeparatorStyle = .none
    window.isMovableByWindowBackground = true
    NSApp.appearance =
      model.appearance == 0 ? nil : NSAppearance(named: model.appearance == 1 ? .aqua : .darkAqua)
    window.backgroundColor = .windowBackgroundColor
    window.contentMinSize = NSSize(width: 732, height: 585)
    let view = NSHostingView(rootView: Root(m: model))
    view.sizingOptions = []
    window.contentView = view
    window.setFrame(rect, display: false)
    window.center()
    window.setFrameAutosaveName("CoolTarae.Window")
    model.showWindow = { [weak self] in self?.bring() }
    model.onStatus = { [weak self] in self?.updateStatus() }
    updateStatus()
    #if SHOWCASE
      configureShowcase()
    #else
      model.start()
    #endif
    #if REVIEW
      window.orderBack(nil)
      review()
    #else
      bring()
      if let item = ProcessInfo.processInfo.environment["COOLTARAE_SHOW"] {
        if item == "settings" { model.showSettings = true } else { model.pendingSession = item }
      }
    #endif
  }
  var menuApp: URL {
    Bundle.main.bundleURL.appendingPathComponent(
      "Contents/Helpers/CoolTaraeMenu.app", isDirectory: true)
  }
  func windowWillClose(_ note: Notification) {
    guard let window = note.object as? NSWindow, window === mainWindow, !handingOff else { return }
    handingOff = true
    model.timers.forEach { $0.invalidate() }
    // Let a queued snapshot or a confirmed Trash operation finish before quitting.
    model.queue.async { DispatchQueue.main.async { self.finishClose() } }
  }
  func finishClose() {
    guard handingOff else { return }
    if model.moving || model.saving {
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { self.finishClose() }
      return
    }
    prefs.set(model.page.rawValue, forKey: "resumePage")
    prefs.set(model.detail?.id, forKey: "resumeProject")
    prefs.set(model.projectTab, forKey: "resumeProjectTab")
    prefs.set(model.storageTab, forKey: "resumeStorageTab")
    prefs.set(model.day, forKey: "resumeDay")
    prefs.set(midnight(.now), forKey: "closedOn")
    prefs.synchronize()
    let configuration = NSWorkspace.OpenConfiguration()
    configuration.activates = false
    configuration.addsToRecentItems = false
    NSWorkspace.shared.openApplication(at: menuApp, configuration: configuration) {
      [weak self] agent, error in
      DispatchQueue.main.async {
        guard let self else { return }
        guard self.handingOff else {
          agent?.terminate()
          return
        }
        guard agent != nil, error == nil else {
          self.bring()
          message("메뉴 막대를 시작할 수 없습니다.", error?.localizedDescription ?? "앱을 다시 설치해 주세요.")
          return
        }
        NSApp.terminate(nil)
      }
    }
  }
  @objc func bring() {
    if handingOff {
      handingOff = false
      model.startTimers()
    }
    mainWindow.makeKeyAndOrderFront(nil)
    NSApp.activate(ignoringOtherApps: true)
  }
  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool
  {
    bring()
    return true
  }
  func configureMenus() {
    let bar = NSMenu()
    func submenu(_ name: String) -> NSMenu {
      let parent = NSMenuItem()
      bar.addItem(parent)
      let menu = NSMenu(title: name)
      parent.submenu = menu
      return menu
    }
    let app = submenu("CoolTarae")
    app.addItem(
      withTitle: "CoolTarae 정보", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)),
      keyEquivalent: "")
    app.addItem(withTitle: "설정…", action: #selector(settings), keyEquivalent: ",").target = self
    app.addItem(.separator())
    app.addItem(
      withTitle: "CoolTarae 가리기", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
    app.addItem(
      withTitle: "CoolTarae 종료", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    let file = submenu("파일")
    file.addItem(withTitle: "프로젝트 추가…", action: #selector(add), keyEquivalent: "o").target = self
    file.addItem(withTitle: "새로고침", action: #selector(reload), keyEquivalent: "r").target = self
    file.addItem(
      withTitle: "창 닫기", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
    let edit = submenu("편집")
    for (title, key, selector) in [
      ("실행 취소", "z", "undo:"), ("잘라내기", "x", "cut:"), ("복사", "c", "copy:"), ("붙여넣기", "v", "paste:"),
      ("전체 선택", "a", "selectAll:"),
    ] { edit.addItem(withTitle: title, action: NSSelectorFromString(selector), keyEquivalent: key) }
    let win = submenu("윈도우")
    win.addItem(
      withTitle: "최소화", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
    win.addItem(withTitle: "CoolTarae 열기", action: #selector(bring), keyEquivalent: "").target =
      self
    NSApp.windowsMenu = win
    NSApp.mainMenu = bar
    status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    status.button?.image = menuMark()
    status.button?.imagePosition = .imageLeading
    let menu = NSMenu()
    menu.delegate = self
    status.menu = menu
  }
  @objc func openItem(_ sender: NSMenuItem) {
    model.show(model.feed.sessions.first { $0.id == sender.representedObject as? String })
  }
  @objc func settings() {
    bring()
    model.showSettings = true
  }
  @objc func reload() {
    model.tick(force: true)
    if model.page == .disk || model.page == .projects { model.scan() }
    if model.page == .projects, let p = model.detail { model.open(p) }
  }
  @objc func add() { model.add() }
}
@main struct Start {
  @MainActor static func main() throws {
    let app = NSApplication.shared
    let controller = Controller()
    app.delegate = controller
    withExtendedLifetime(controller) { app.run() }
  }
}
