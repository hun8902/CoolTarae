import AppKit

let appIcons: [Agent: NSImage] = Dictionary(
  uniqueKeysWithValues: Agent.allCases.map { a in
    let url = a.app ?? URL(fileURLWithPath: "/Applications/" + a.rawValue + ".app")
    return (a, NSWorkspace.shared.icon(forFile: url.path))
  })

extension Controller {
  // The menu is the only surface outside the main window. No automatic popups.
  func updateStatus() {
    guard let button = status.button else { return }
    let live = model.feed.live
    let waiting = live.filter { $0.phase == .ask }.count
    let change = model.recentChange
    var mark = ""
    if waiting > 0 {
      mark = "!"
    } else if let change {
      switch change.phase {
      case .done: mark = "✓"
      case .failed: mark = "!"
      case .stopped: mark = "■"
      default: break
      }
    }
    let amount = live.isEmpty ? "" : String(live.count)
    button.title =
      model.statusDetails && (!amount.isEmpty || !mark.isEmpty)
      ? " " + amount + mark : ""
    let info =
      waiting > 0
      ? " · 확인 필요 \(waiting)개"
      : change.map { " · \($0.phase.rawValue)" } ?? ""
    let summary = "CoolTarae · 진행 중인 작업 \(live.count)개" + info
    button.toolTip = summary
    button.setAccessibilityLabel(summary)
  }

  func menuNeedsUpdate(_ menu: NSMenu) {
    menu.removeAllItems()
    func section(_ name: String) {
      menu.addItem(NSMenuItem.sectionHeader(title: name))
    }
    func task(_ s: Session) {
      let label = String(
        model.name(s).split(whereSeparator: \.isNewline).joined(separator: " ").prefix(36))
      let stampText = s.phase == .busy ? duration(s.start) : s.phase.rawValue
      let row = menu.addItem(
        withTitle: "\(s.agent.rawValue)  ·  \(label)    \(stampText)",
        action: #selector(openItem(_:)), keyEquivalent: "")
      row.representedObject = s.id
      row.target = self
      row.toolTip = model.name(s)
      let icon = appIcons[s.agent]?.copy() as? NSImage
      icon?.size = NSSize(width: 17, height: 17)
      row.image = icon
    }
    let live = model.feed.live
    if live.isEmpty { section("진행 중인 작업 없음") }
    let waiting = live.filter { $0.phase == .ask }
    let running = live.filter { $0.phase == .busy }
    if !waiting.isEmpty {
      section("확인 필요  \(waiting.count)")
      waiting.forEach(task)
    }
    if !running.isEmpty {
      section("작업 중  \(running.count)")
      running.forEach(task)
    }
    let history = model.feed.sessions.filter { !$0.phase.live }.prefix(3)
    if !history.isEmpty {
      menu.addItem(.separator())
      section("최근 작업")
      history.forEach(task)
    }
    menu.addItem(.separator())
    menu.addItem(withTitle: "CoolTarae 열기", action: #selector(bring), keyEquivalent: "").target =
      self
    menu.addItem(withTitle: "설정…", action: #selector(settings), keyEquivalent: "").target = self
    menu.addItem(
      withTitle: "CoolTarae 종료", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
  }
}

@MainActor func menuMark() -> NSImage? {
  let image = Bundle.main.url(forResource: "MenuMark", withExtension: "png").flatMap(
    NSImage.init(contentsOf:))
  image?.isTemplate = true
  image?.size = NSSize(width: 19, height: 19)
  return image ?? NSImage(systemSymbolName: "waveform", accessibilityDescription: "CoolTarae")
}
