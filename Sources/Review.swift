#if REVIEW
  import SwiftUI
  import AppKit
  extension Controller {
    func capture(_ window: NSWindow, _ name: String, _ crop: CGRect? = nil) {
      guard let v = window.contentView else { return }
      v.layoutSubtreeIfNeeded()
      let region = crop.map { v.convert($0, from: nil) } ?? v.bounds
      if let r = v.bitmapImageRepForCachingDisplay(in: region) {
        v.cacheDisplay(in: region, to: r)
        let dest = URL(fileURLWithPath: CommandLine.arguments[1]).appendingPathComponent(
          name + ".png")
        try? r.representation(using: .png, properties: [:])?.write(to: dest)
      }
    }
    func rail(_ kind: RailKind) -> OpticalRail? {
      func find(_ view: NSView) -> OpticalRail? {
        if let r = view as? OpticalRail, r.railKind == kind { return r }
        for sub in view.subviews {
          if let x = find(sub) { return x }
        }
        return nil
      }
      return find(mainWindow.contentView!)
    }
    func input(_ view: OpticalRail, _ x: CGFloat, _ type: NSEvent.EventType) {
      let p = view.convert(CGPoint(x: x, y: view.bounds.midY), to: nil)
      guard
        let event = NSEvent.mouseEvent(
          with: type, location: p, modifierFlags: [],
          timestamp: ProcessInfo.processInfo.systemUptime,
          windowNumber: mainWindow.windowNumber, context: nil, eventNumber: 1, clickCount: 1,
          pressure: type == .leftMouseUp ? 0 : 1)
      else { return }
      if type == .leftMouseDown {
        let root = mainWindow.contentView!
        let hit = root.hitTest(root.superview!.convert(p, from: nil))
        print(
          "hit \(view.railKind) \(hit === view) \(String(describing:hit.map{Swift.type(of:$0)}))")
      }
      mainWindow.sendEvent(event)
    }
    func wait(_ seconds: Double) async { try? await Task.sleep(nanoseconds: UInt64(seconds * 1e9)) }
    func review() {
      guard CommandLine.arguments.count > 1 else { return }
      Task { @MainActor in
        while !model.initial { await wait(0.25) }
        NSApp.appearance = NSAppearance(named: .aqua)
        await wait(0.7)
        let menu = status.menu!
        menuNeedsUpdate(menu)
        let count = menu.items.filter { $0.representedObject != nil }.count
        let floating = NSApp.windows.filter {
          $0.isVisible && $0 is NSPanel && $0.level == .statusBar
        }
        print(
          "menu rows \(count) live \(model.feed.live.count) floating panels \(floating.count) status \(status.button?.title ?? "")"
        )
        capture(mainWindow, "journal")
        if let day = rail(.days) {
          input(day, day.bounds.width * 6.5 / 7, .leftMouseDown)
          await wait(0.16)
          for i in 1...22 {
            input(day, day.bounds.width * (6.5 - Double(i) / 9) / 7, .leftMouseDragged)
            await wait(0.02)
            if i == 16 { capture(mainWindow, "dayDrag") }
          }
          print("days preview \(model.day != midnight(.now)) lift \(day.strength)")
          input(day, day.bounds.width * 4.1 / 7, .leftMouseUp)
          await wait(0.4)
          print("day committed \(model.day == offsetDay(midnight(.now),-2))")
        }
        model.jump(.now)
        NSApp.appearance = NSAppearance(named: .darkAqua)
        await wait(0.6)
        capture(mainWindow, "dark")
        mainWindow.setContentSize(NSSize(width: 800, height: 615))
        await wait(0.25)
        if let dock = rail(.dock) {
          let rect = CGRect(x: mainWindow.frame.width / 2 - 235, y: 0, width: 470, height: 112)
          let recording = CommandLine.arguments.contains("--frames")
          for i in 0...94 {
            if i == 5 { input(dock, 71, .leftMouseDown) }
            if (11...48).contains(i) {
              input(dock, 71 + 290 * (1 - cos(CGFloat(i - 11) * .pi / 37)) / 2, .leftMouseDragged)
            }
            if (49...71).contains(i) {
              input(dock, 361 - 186 * (1 - cos(CGFloat(i - 49) * .pi / 22)) / 2, .leftMouseDragged)
            }
            if i == 72 {
              print(
                "held screen \(model.page) center \(dock.centerX) lift \(dock.strength) samples \(dock.samples)"
              )
              input(dock, 175, .leftMouseUp)
            }
            await wait(recording ? 0.026 : 0.018)
            if i == 22 { capture(mainWindow, "drag") }
            if i == 47 { capture(mainWindow, "edge") }
            if recording { capture(mainWindow, String(format: "frame%03d", i), rect) }
          }
          print("dock released \(model.page) at \(dock.centerX) lift \(dock.strength)")
        }
        mainWindow.setContentSize(NSSize(width: 922, height: 704))
        if let p = model.projects.first { model.open(p) }
        await wait(0.65)
        capture(mainWindow, "shelf")
        if let tab = rail(.tabs) {
          input(tab, 39, .leftMouseDown)
          input(tab, 138, .leftMouseDragged)
          await wait(0.15)
          capture(mainWindow, "tabDrag")
          input(tab, 138, .leftMouseUp)
          await wait(0.42)
          print("project tab \(model.projectTab)")
        }
        mainWindow.setContentSize(NSSize(width: 732, height: 585))
        model.go(.sessions)
        model.move(-1)
        await wait(0.65)
        capture(mainWindow, "narrow")
        model.searching = true
        await wait(0.42)
        capture(mainWindow, "search")
        mainWindow.setContentSize(NSSize(width: 922, height: 704))
        model.go(.disk)
        NSApp.appearance = NSAppearance(named: .aqua)
        while model.checking || model.scanning { await wait(0.5) }
        await wait(0.58)
        var usage = rusage()
        getrusage(RUSAGE_SELF, &usage)
        print(
          "inventory", model.library.all.count, "copies", model.library.pairs.count, "size",
          model.library.reclaim, "rssPeakMiB", Int(usage.ru_maxrss) / 1_048_576)
        capture(mainWindow, "clean")
        if model.pairs.count > 12 {
          @MainActor func chart(_ x: CGFloat, _ type: NSEvent.EventType) {
            let pt = NSPoint(x: x, y: mainWindow.frame.height - 143)
            if let event = NSEvent.mouseEvent(
              with: type, location: pt, modifierFlags: [],
              timestamp: ProcessInfo.processInfo.systemUptime,
              windowNumber: mainWindow.windowNumber, context: nil, eventNumber: 2, clickCount: 1,
              pressure: type == .leftMouseUp ? 0 : 1)
            {
              mainWindow.sendEvent(event)
            }
          }
          chart(82, .leftMouseDown)
          await wait(0.1)
          chart(172, .leftMouseDragged)
          await wait(0.15)
          capture(mainWindow, "range")
          chart(172, .leftMouseUp)
          print("chart selection \(model.selected.count)")
          model.selected = []
        }
        if let tab = rail(.tabs) {
          input(tab, 155, .leftMouseDown)
          input(tab, 155, .leftMouseUp)
          await wait(0.35)
          print("storage tab \(model.storageTab)")
        }
        if let row = menu.items.first(where: { $0.representedObject != nil }) {
          model.showWindow = nil
          openItem(row)
          print(
            "menu opened matching conversation \(model.previewing && model.inspector?.id == (row.representedObject as? String))"
          )
          model.previewing = false
        }
        NSApp.terminate(nil)
      }
    }
  }
#endif
