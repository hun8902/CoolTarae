import AppKit
import Foundation

// Only AppKit, the local status readers, and optional snapshots live here.
// No SwiftUI window graph or day, artifact, message, or Git index.
struct MenuModel {
  var feed = Feed()
  var recentChange: Session?
  var statusDetails = true
  var labels: [String: String] = [:]
  func name(_ s: Session) -> String { labels[s.id] ?? s.title }
}

// Confined to the serial CoolTarae.Status queue.
final class MenuReader: @unchecked Sendable {
  private var codexStamp = [Date]()
  private var otherStamp = [Date]()
  private var codexRows = [Session]()
  private var otherRows = [Session]()
  private var claudeRows = [Session]()
  private var watched: [String: Revision] = [:]
  private struct Revision: Equatable {
    var inode: UInt64 = 0, seconds: Int = 0, nanos: Int = 0
    init(_ path: String) {
      var detail = stat()
      if lstat(path, &detail) == 0 {
        inode = detail.st_ino
        seconds = detail.st_mtimespec.tv_sec
        nanos = detail.st_mtimespec.tv_nsec
      }
    }
  }
  private var cycle = 0
  private func marks(_ name: String) -> [Date] {
    ["", "-wal", "-journal"].map { changed(file(name + $0)) }
  }
  func read() -> Feed {
    let c = marks(".codex/state_5.sqlite") + marks(".codex/thread_history_1.sqlite")
    let g = marks(".gemini/antigravity/conversation_summaries.db")
    // Recheck even unchanged databases periodically for stale-running timeouts.
    if c != codexStamp || cycle == 0 {
      var feed = Feed()
      feed.codex(compact: true)
      codexStamp = c
      codexRows = feed.sessions
    }
    if g != otherStamp || cycle == 0 {
      var feed = Feed()
      feed.gemini()
      otherStamp = g
      otherRows = feed.sessions
    }
    // Directory stamps cover newly created and removed sessions. Never cache
    // message bodies. Refresh active timeouts even if no files were written.
    if watched.isEmpty || (cycle == 0 && claudeRows.contains(where: { $0.phase == .busy }))
      || watched.contains(where: { Revision($0.key) != $0.value })
    {
      var fresh = Feed()
      var stamps = [String: Revision]()
      fresh.claude { url in
        let path = url.path
        stamps[path] = Revision(path)
      }
      watched = stamps
      claudeRows = fresh.sessions
    }
    cycle = (cycle + 1) % 6
    var feed = Feed(sessions: claudeRows)
    feed.sessions.append(contentsOf: codexRows)
    feed.sessions.append(contentsOf: otherRows)
    feed.sessions.sort { $0.date > $1.date }
    return feed
  }
}

@MainActor final class Controller: NSObject, NSApplicationDelegate, NSMenuDelegate {
  var model = MenuModel()
  var status: NSStatusItem!
  private var refreshing = false
  private var clear: DispatchWorkItem?
  private var saving = false
  private var stopping = false
  private let reader = MenuReader()
  private let queue = DispatchQueue(label: "CoolTarae.Status", qos: .utility)
  private let parent = Bundle.main.bundleURL.deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent()
  private var projects = [Project]()
  func applicationDidFinishLaunching(_ notification: Notification) {
    guard parent.pathExtension == "app", let id = Bundle(url: parent)?.bundleIdentifier else {
      NSApp.terminate(nil)
      return
    }
    let config = UserDefaults.standard.persistentDomain(forName: id) ?? [:]
    model.statusDetails = !(config["menuIconOnly"] as? Bool ?? false)
    model.labels = config["labels"] as? [String: String] ?? [:]
    projects = (config["watch"] as? [String] ?? []).map {
      let root = URL(fileURLWithPath: $0)
      return Project(name: root.lastPathComponent, root: root)
    }
    status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    status.button?.image = menuMark()
    status.button?.imagePosition = .imageLeading
    let menu = NSMenu()
    menu.delegate = self
    status.menu = menu
    updateStatus()
    refresh()
    let timer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
      MainActor.assumeIsolated { self?.refresh() }
    }
    timer.tolerance = 0.5
    if !projects.isEmpty {
      Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { [weak self] _ in
        MainActor.assumeIsolated { self?.save() }
      }.tolerance = 10
    }
  }
  private func refresh() {
    guard !refreshing && !stopping else { return }
    refreshing = true
    let reader = reader
    queue.async {
      let feed = autoreleasepool { reader.read() }
      DispatchQueue.main.async {
        self.refreshing = false
        let previous = self.model.feed.live
        let recent = feed.sessions.filter { !$0.phase.live }.prefix(3)
        let compact = Feed(sessions: feed.live + recent)
        if compact == self.model.feed { return }
        self.model.feed = compact
        if let done = feed.sessions.first(where: { s in
          s.phase.finished && previous.contains(where: { $0.id == s.id })
        }) {
          self.model.recentChange = done
          self.clear?.cancel()
          let job = DispatchWorkItem { [weak self = self] in
            self?.model.recentChange = nil
            self?.updateStatus()
          }
          self.clear = job
          DispatchQueue.main.asyncAfter(deadline: .now() + 8, execute: job)
        }
        self.updateStatus()
      }
    }
  }
  func save() {
    guard !saving && !stopping else { return }
    saving = true
    let work = projects
    DispatchQueue.global(qos: .utility).async {
      for project in work {
        autoreleasepool { _ = try? Vault.save(project, automatic: true) }
      }
      DispatchQueue.main.async {
        self.saving = false
        if self.stopping { NSApp.reply(toApplicationShouldTerminate: true) }
      }
    }
  }
  func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    if saving {
      stopping = true
      status.isVisible = false
      return .terminateLater
    }
    return .terminateNow
  }
  private func show(_ item: String? = nil) {
    let cfg = NSWorkspace.OpenConfiguration()
    cfg.activates = true
    if let item { cfg.environment = ["COOLTARAE_SHOW": item] }
    NSWorkspace.shared.openApplication(at: parent, configuration: cfg) { app, error in
      DispatchQueue.main.async {
        if let error {
          NSAlert(error: error).runModal()
        } else if app != nil {
          NSApp.terminate(nil)
        }
      }
    }
  }
  @objc func bring() { show() }
  @objc func openItem(_ sender: NSMenuItem) { show(sender.representedObject as? String) }
  @objc func settings() { show("settings") }
}

@main struct MenuApp {
  @MainActor static func main() {
    let app = NSApplication.shared
    let owner = Controller()
    app.delegate = owner
    withExtendedLifetime(owner) { app.run() }
  }
}
