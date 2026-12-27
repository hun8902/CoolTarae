import AppKit
import SwiftUI

// Isolate the page so the lens can sample its own window without capturing itself,
// the user's desktop or any other application.
final class Underlay {
  weak var page: NSView?
  @MainActor func crop(for lens: NSView) -> CGImage? {
    guard let page, let window = lens.window, page.window === window else { return nil }
    let region = page.convert(lens.bounds, from: lens)
    guard page.bounds.insetBy(dx: -1, dy: -1).contains(region),
      let bitmap = page.bitmapImageRepForCachingDisplay(in: region)
    else { return nil }
    page.cacheDisplay(in: region, to: bitmap)
    return bitmap.cgImage
  }
}

struct PagesHost: NSViewRepresentable {
  let m: Model, backdrop: Underlay
  func makeNSView(context: Context) -> NSHostingView<ContentPages> {
    let host = NSHostingView(rootView: ContentPages(m: m))
    host.sizingOptions = []
    backdrop.page = host
    return host
  }
  func updateNSView(_ host: NSHostingView<ContentPages>, context: Context) {}
}

enum RailKind { case dock, days, tabs, settings }
struct RailCell: Equatable {
  var name: String
  var symbol = ""
  var day = ""
  var bins = [Int]()
  var label = ""
}
private struct StripInk: View {
  var cells: [RailCell]
  var kind: RailKind
  var size: CGSize
  var lit: Bool
  var dark: Bool
  var ticksOnly = false
  var body: some View {
    let dx = size.width / CGFloat(cells.count)
    let ink = dark ? Color(0xff9d72) : Color(0xab260b)
    let dim = dark ? Color(0xe3e2e1) : Color(0x383736)
    HStack(spacing: 0) {
      ForEach(cells.indices, id: \.self) { i in
        let cell = cells[i]
        Group {
          if kind == .days {
            VStack(spacing: 7) {
              HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(cell.name).font(.system(size: 11.5, weight: .medium))
                Text(cell.day).font(.system(size: 16, weight: .semibold, design: .rounded))
              }
              .opacity(ticksOnly ? 0 : 1)
              DayTicks(bins: cell.bins, active: lit, dark: dark)
                .opacity(ticksOnly ? 1 : 0)
                .padding(.horizontal, dx * 0.07).frame(height: 44)
            }
          } else if kind == .dock {
            HStack(spacing: 6) {
              Image(systemName: cell.symbol).font(.system(size: 15, weight: .medium))
              Text(cell.name).font(.system(size: 14, weight: .semibold))
            }
          } else {
            Text(cell.name).font(.system(size: 13, weight: .medium))
          }
        }.foregroundStyle(lit ? ink : dim).lineLimit(1).frame(width: dx, height: size.height)
      }
    }.frame(width: size.width, height: size.height)
      .environment(\.colorScheme, dark ? .dark : .light)
  }
}

struct LiquidRail: View {
  let cells: [RailCell]
  let kind: RailKind
  let index: Int
  var source: Underlay? = nil
  var preview: ((Int) -> Void)? = nil
  let select: (Int) -> Void
  @Environment(\.colorScheme) private var scheme
  @Environment(\.accessibilityReduceMotion) private var reduce
  @Environment(\.accessibilityReduceTransparency) private var opaque

  var body: some View {
    RailBridge(
      cells: cells, kind: kind, index: index, dark: scheme == .dark,
      reduce: reduce, opaque: opaque, source: source, preview: preview, select: select
    )
    .accessibilityRepresentation {
      HStack {
        ForEach(cells.indices, id: \.self) { i in
          Button(cells[i].label.isEmpty ? cells[i].name : cells[i].label) { select(i) }
            .accessibilityAddTraits(i == index ? .isSelected : [])
        }
      }
    }
  }
}

struct GlassTabs: View {
  let labels: [String]
  let index: Int
  var settings: Bool = false
  let select: (Int) -> Void
  var body: some View {
    LiquidRail(
      cells: labels.map { RailCell(name: $0) }, kind: settings ? .settings : .tabs,
      index: index, select: select
    )
    .frame(height: 40)
    .background {
      if settings {
        Capsule().fill(.primary.opacity(0.048)).padding(.vertical, 2)
      }
    }
  }
}

private struct RailBridge: NSViewRepresentable {
  let cells: [RailCell], kind: RailKind, index: Int, dark: Bool, reduce: Bool, opaque: Bool
  let source: Underlay?, preview: ((Int) -> Void)?, select: (Int) -> Void
  func makeNSView(context: Context) -> OpticalRail { OpticalRail(frame: .zero) }
  func updateNSView(_ v: OpticalRail, context: Context) {
    v.apply(self)
  }
  static func dismantleNSView(_ v: OpticalRail, coordinator: ()) { v.stop() }
}

@MainActor final class OpticalRail: NSView {
  #if REVIEW
    var railKind: RailKind { spec.kind }
    var samples = 0
    var centerX: CGFloat { x }
    var strength: CGFloat { lift }
  #endif
  private var spec: RailBridge!
  private var ticks: CGImage?, litTicks: CGImage?
  private var normal: CGImage?, lit: CGImage?, substrate: CGContext?
  private var cachedSize = CGSize.zero
  private var rasterSurface: CGContext?
  private var cachedScale: CGFloat = 0
  private var timer: Timer?
  private var last: TimeInterval = 0
  private var lastSample: TimeInterval = 0
  private var scrolled = false
  private var hover: Int?
  private var tracking: NSTrackingArea?
  private var pull: CGFloat = 0
  private var targetPull: CGFloat = 0
  private var pointer: CGPoint = .zero
  private var startPoint: CGPoint = .zero
  private var keyAtStart = false
  private var held = false, catching = false
  private var lastPreview = -1
  private var x: CGFloat = 0, target: CGFloat = 0, speed: CGFloat = 0
  private var lift: CGFloat = 0, glow: CGFloat = 0
  private var active = -1
  private var dock: Bool { spec.kind == .dock }
  private var days: Bool { spec.kind == .days }
  private var flat: Bool { spec.reduce || spec.opaque }
  private var px: CGFloat { window?.backingScaleFactor ?? 2 }
  private var track: CGRect {
    bounds.insetBy(dx: dock ? 19 : 0, dy: dock ? 10 : 0)
  }
  private var step: CGFloat { track.width / CGFloat(max(1, spec.cells.count)) }
  private func center(_ i: Int) -> CGFloat { track.minX + step * (CGFloat(i) + 0.5) }
  private func segment(_ u: CGFloat) -> Int {
    min(spec.cells.count - 1, max(0, Int((u - track.minX) / max(1, step))))
  }
  override var mouseDownCanMoveWindow: Bool { false }
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
  override func hitTest(_ point: NSPoint) -> NSView? {
    guard let spec, !spec.cells.isEmpty else { return nil }
    return track.insetBy(dx: dock ? -5 : 0, dy: dock ? -5 : 0).contains(
      convert(point, from: superview)) ? self : nil
  }
  override func updateTrackingAreas() {
    super.updateTrackingAreas()
    if let tracking { removeTrackingArea(tracking) }
    let area = NSTrackingArea(
      rect: .zero,
      options: [.activeInKeyWindow, .mouseMoved, .mouseEnteredAndExited, .inVisibleRect],
      owner: self)
    tracking = area
    addTrackingArea(area)
  }
  override func mouseEntered(with event: NSEvent) { mouseMoved(with: event) }
  override func mouseMoved(with event: NSEvent) {
    let p = convert(event.locationInWindow, from: nil)
    let next = track.contains(p) ? segment(p.x) : nil
    if next != hover {
      hover = next
      needsDisplay = true
    }
  }
  override func mouseExited(with event: NSEvent) {
    hover = nil
    needsDisplay = true
  }

  fileprivate func apply(_ new: RailBridge) {
    let dirty =
      spec == nil || spec.cells != new.cells || spec.dark != new.dark || spec.kind != new.kind
    spec = new
    if dirty {
      normal = nil
      lit = nil
      substrate = nil
    }
    if active != new.index && !held {
      let travel = active >= 0 && bounds.width > 0 && !flat
      active = new.index
      target = center(active)
      if travel {
        catching = true
        glow = 0.4
        startPoint = CGPoint(x: target, y: bounds.midY)
        start()
      } else {
        x = target
      }
    }
    if flat {
      lift = 0
      speed = 0
      pull = 0
      x = target
    }
    if dirty || timer != nil || flat { needsDisplay = true }
  }

  override func mouseDown(with event: NSEvent) {
    guard window?.attachedSheet == nil else { return }
    keyAtStart = window?.isKeyWindow == true
    NotificationCenter.default.addObserver(
      self, selector: #selector(cancelTracking(_:)), name: NSWindow.didResignKeyNotification,
      object: window)
    held = true
    catching = false
    lastPreview = spec.index
    startPoint = convert(event.locationInWindow, from: nil)
    pointer = startPoint
    glow = flat ? 0 : 1
    if dock && !flat {
      NotificationCenter.default.addObserver(
        self, selector: #selector(pageMoved(_:)), name: NSView.boundsDidChangeNotification,
        object: nil)
    }
    sample()
    follow(pointer)
  }
  override func mouseDragged(with event: NSEvent) {
    if held { follow(convert(event.locationInWindow, from: nil)) }
  }
  private func follow(_ p: CGPoint) {
    pointer = p
    let i = segment(p.x)
    let left = center(0)
    let right = center(spec.cells.count - 1)
    let edge = max(left, min(right, p.x))
    let outside = p.x - max(track.minX, min(track.maxX, p.x))
    targetPull = dock && !flat ? 12 * tanh(outside / 60) : 0
    target = flat ? center(i) : edge + (p.x - edge - outside) * 0.14 + targetPull * 0.62
    if i != lastPreview {
      lastPreview = i
      spec.preview?(i)
    }
    if flat { x = target }
    start()
  }
  override func mouseUp(with event: NSEvent) {
    guard held else { return }
    let point = convert(event.locationInWindow, from: nil)
    finish(abs(point.y - bounds.midY) > bounds.height / 2 + 58 ? nil : segment(point.x))
  }
  override func cancelOperation(_ sender: Any?) { if held { finish(nil) } }
  private func finish(_ item: Int?) {
    held = false
    NotificationCenter.default.removeObserver(
      self, name: NSView.boundsDidChangeNotification, object: nil)
    NotificationCenter.default.removeObserver(
      self, name: NSWindow.didResignKeyNotification, object: nil)
    targetPull = 0
    let next = item ?? active
    target = center(next)
    catching = !flat && abs(x - target) > 4
    if flat { x = target }
    hover = nil
    if item == nil { spec.preview?(active) }
    if next != active || spec.preview != nil {
      active = next
      spec.select(next)
    }
    start()
  }

  private func start() {
    guard timer == nil else { return }
    needsDisplay = true
    guard !flat else { return }
    last = CACurrentMediaTime()
    let fps = min(120, max(60, window?.screen?.maximumFramesPerSecond ?? 60))
    let t = Timer(timeInterval: 1.0 / Double(fps), repeats: true) { [weak self] _ in
      MainActor.assumeIsolated { self?.advance() }
    }
    timer = t
    RunLoop.main.add(t, forMode: .common)
  }
  @objc private func cancelTracking(_ n: Notification) {
    if held { finish(nil) }
  }
  @objc private func pageMoved(_ n: Notification) {
    guard let view = n.object as? NSClipView, view.window === window else { return }
    scrolled = true
    if held && timer == nil { start() }
  }
  func stop() {
    NotificationCenter.default.removeObserver(
      self, name: NSView.boundsDidChangeNotification, object: nil)
    NotificationCenter.default.removeObserver(
      self, name: NSWindow.didResignKeyNotification, object: nil)
    scrolled = false
    timer?.invalidate()
    timer = nil
    rasterSurface = nil
    substrate = nil
  }
  private func advance() {
    let time = CACurrentMediaTime()
    let delta = min(0.04, max(0.001, time - last))
    last = time
    if held && ((keyAtStart && window?.isKeyWindow == false) || window?.isVisible != true) {
      finish(nil)
    }
    // Stable integration independent of event or display refresh rate.
    let frequency: CGFloat = held ? 43 : 30
    let iterations = max(1, Int(ceil(delta * 240)))
    let dt = delta / Double(iterations)
    for _ in 0..<iterations {
      speed += ((target - x) * frequency * frequency - 1.55 * frequency * speed) * dt
      x += speed * dt
    }
    if abs(x - target) < 3 { catching = false }
    let goal: CGFloat = held || catching ? 1 : 0
    lift += (goal - lift) * (1 - exp(-delta * (goal > 0 ? 26 : 17)))
    pull += (targetPull - pull) * (1 - exp(-delta * 20))
    if !held { glow *= exp(-delta * 9) }
    // Reuse a single sample while the page is stationary. Under simultaneous
    // scrolling update the small crop, without capturing on every pointer move.
    if (held || catching) && (substrate == nil || (scrolled && time - lastSample > 1.0 / 30)) {
      sample()
    }
    if held && !scrolled && abs(x - target) < 0.06 && abs(speed) < 0.5
      && abs(pull - targetPull) < 0.05 && lift > 0.999
    {
      timer?.invalidate()
      timer = nil
    }
    if flat
      || (!held && !catching && abs(x - target) < 0.12 && abs(speed) < 1 && lift < 0.004
        && glow < 0.012)
    {
      x = target
      speed = 0
      lift = 0
      glow = 0
      pull = 0
      stop()
    }
    needsDisplay = true
  }
  private func ensureInk() {
    if cachedSize != bounds.size || cachedScale != px {
      rasterSurface = nil
      cachedSize = bounds.size
      cachedScale = px
      normal = nil
      substrate = nil
      if !held {
        x = center(active)
        target = x
        speed = 0
      }
    }
    guard normal == nil else { return }
    func raster(_ accent: Bool, ticksOnly: Bool = false) -> CGImage? {
      let ink = StripInk(
        cells: spec.cells, kind: spec.kind, size: track.size, lit: accent, dark: spec.dark,
        ticksOnly: ticksOnly)
      let r = ImageRenderer(content: ink)
      r.scale = px
      return r.cgImage
    }
    normal = raster(false)
    lit = raster(true)
    if days {
      ticks = raster(false, ticksOnly: true)
      litTicks = raster(true, ticksOnly: true)
    }
  }
  private func buffer(_ size: CGSize) -> CGContext? {
    Self.glassBuffer(size, scale: px)
  }
  static func glassBuffer(_ size: CGSize, scale px: CGFloat) -> CGContext? {
    CGContext(
      data: nil, width: Int((size.width * px).rounded()), height: Int((size.height * px).rounded()),
      bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
  }
  private func sample() {
    lastSample = CACurrentMediaTime()
    scrolled = false
    guard !flat, bounds.width > 0, bounds.height > 0 else { return }
    ensureInk()
    guard let plane = buffer(bounds.size) else { return }
    plane.scaleBy(x: px, y: px)
    plane.setFillColor(
      (spec.dark ? NSColor(white: 0.18, alpha: 1) : NSColor(white: 0.992, alpha: 1)).cgColor)
    plane.fill(bounds)
    if let page = spec.source?.crop(for: self) {
      #if REVIEW
        if samples == 0 { print("PASS live page crop \(page.width)x\(page.height)") }
        samples += 1
      #endif
      // Prefilter the page only, keeping the icons and labels in sharp focus.
      plane.setAlpha(spec.dark ? 0.31 : 0.26)
      if let down = buffer(CGSize(width: bounds.width * 0.5 / px, height: bounds.height * 0.5 / px))
      {
        down.interpolationQuality = .high
        down.draw(page, in: CGRect(x: 0, y: 0, width: down.width, height: down.height))
        plane.interpolationQuality = .high
        plane.draw(down.makeImage() ?? page, in: bounds)
      } else {
        plane.draw(page, in: bounds)
      }
      plane.setAlpha(1)
    }
    // Only the histogram belongs in the refracted image. Navigation text is
    // composited afterwards, outside every optical filter and highlight.
    if days, let litTicks { plane.draw(litTicks, in: track) }
    substrate = plane
  }
  private func warp(_ rect: CGRect, radius: CGFloat, velocity: CGFloat) -> CGImage? {
    guard let src = substrate else { return nil }
    return Self.refract(src, rect, radius, lift, velocity, px)
  }
  static func refract(
    _ src: CGContext, _ rect: CGRect, _ radius: CGFloat, _ lift: CGFloat, _ velocity: CGFloat,
    _ px: CGFloat
  ) -> CGImage? {
    guard let dst = glassBuffer(rect.size, scale: px), let a = src.data, let b = dst.data else {
      return nil
    }
    warpLens(
      a.assumingMemoryBound(to: UInt8.self), Int32(src.width), Int32(src.height),
      Int32(src.bytesPerRow),
      b.assumingMemoryBound(to: UInt8.self), Int32(dst.width), Int32(dst.height),
      Int32(dst.bytesPerRow),
      Float(rect.midX * px), Float(CGFloat(src.height) - rect.midY * px), Float(radius * px),
      Float(lift), Float(velocity))
    return dst.makeImage()
  }

  override func draw(_ dirtyRect: NSRect) {
    guard let spec, !spec.cells.isEmpty, track.width > 1, track.height > 1,
      let g = NSGraphicsContext.current?.cgContext
    else { return }
    ensureInk()
    // During drags, flatten the small interactive strip in one 8-bit surface.
    // AppKit otherwise records and replays separate HDR shadows and blend passes.
    if dock && (timer != nil || held) {
      if rasterSurface == nil {
        rasterSurface = buffer(bounds.size)
        rasterSurface?.scaleBy(x: px, y: px)
      }
      if let surface = rasterSurface {
        surface.clear(bounds)
        surface.saveGState()
        render(surface, spec)
        surface.restoreGState()
        if let image = surface.makeImage() {
          g.draw(image, in: bounds)
          return
        }
      }
    }
    render(g, spec)
  }
  private func render(_ g: CGContext, _ spec: RailBridge) {
    let dark = spec.dark
    let light = NSColor.white
    let shadow = NSColor.black
    let tint = NSColor(srgbRed: 1, green: 0.335, blue: 0.145, alpha: 1)
    let backdrop = dark ? NSColor(white: 0.17, alpha: 1) : NSColor(white: 0.995, alpha: 1)
    func path(_ rect: CGRect, _ radius: CGFloat) -> CGPath {
      let r = min(radius, rect.width / 2, rect.height / 2)
      return CGPath(roundedRect: rect, cornerWidth: r, cornerHeight: r, transform: nil)
    }
    func wash(_ shape: CGPath, _ color: NSColor, _ alpha: CGFloat) {
      g.setFillColor(color.withAlphaComponent(alpha).cgColor)
      g.addPath(shape)
      g.fillPath()
    }
    func gradient(_ shape: CGPath, _ rect: CGRect, _ from: NSColor, _ to: NSColor) {
      guard
        let ramp = CGGradient(
          colorsSpace: CGColorSpaceCreateDeviceRGB(),
          colors: [from.cgColor, to.cgColor] as CFArray, locations: [0, 1])
      else { return }
      g.saveGState()
      g.addPath(shape)
      g.clip()
      g.drawLinearGradient(
        ramp, start: CGPoint(x: rect.midX, y: rect.maxY),
        end: CGPoint(x: rect.midX, y: rect.minY), options: [])
      g.restoreGState()
    }
    func halo(_ center: CGPoint, _ extent: CGFloat, _ strength: CGFloat) {
      guard
        let glow = CGGradient(
          colorsSpace: CGColorSpaceCreateDeviceRGB(),
          colors: [light.withAlphaComponent(strength).cgColor, light.withAlphaComponent(0).cgColor]
            as CFArray, locations: [0, 1])
      else { return }
      g.drawRadialGradient(
        glow, startCenter: center, startRadius: 0, endCenter: center, endRadius: extent, options: []
      )
    }
    func stroke(_ shape: CGPath, _ color: NSColor, _ alpha: CGFloat, _ width: CGFloat) {
      g.setLineWidth(width)
      g.setStrokeColor(color.withAlphaComponent(alpha).cgColor)
      g.addPath(shape)
      g.strokePath()
    }
    if dock {
      let bar = track.insetBy(dx: -5 - abs(pull) / 2 - 2 * lift, dy: -5 - 2.0 * lift).offsetBy(
        dx: pull / 2, dy: 0)
      let shape = path(bar, bar.height / 2)
      // The dock background already has the outer shadow.
      wash(shape, backdrop, spec.opaque ? 1 : (dark ? 0.67 : 0.64) + 0.17 * lift)
      if glow > 0 {
        g.saveGState()
        g.addPath(shape)
        g.clip()
        halo(startPoint, 100 + 42 * (1 - glow), glow * (dark ? 0.16 : 0.8))
        g.restoreGState()
      }
      stroke(shape, light, dark ? 0.18 : 0.91, 0.75)
      stroke(
        path(bar.insetBy(dx: -0.55, dy: -0.55), bar.height / 2), shadow, dark ? 0.35 : 0.052, 0.65)
    }
    if !held, let hover, hover != active {
      let r = CGRect(
        x: center(hover) - step / 2 + 1, y: track.minY + 2, width: step - 2,
        height: track.height - 4)
      wash(path(r, days ? 22 : r.height / 2), dark ? light : shadow, dark ? 0.06 : 0.038)
    }
    if days, let ticks { g.draw(ticks, in: track) }
    let v = max(-1, min(1, speed / 1850))
    let stretch = abs(v) * lift
    let w = (step - (days ? 4 : 1)) * (1 + (days ? 0.052 : 0.103) * lift + 0.19 * stretch)
    let h =
      (track.height - (dock ? 0 : days ? 6 : 9))
      * (1 + (dock ? 0.29 : days ? 0.058 : 0.23) * lift - 0.135 * stretch)
    let dy = held && dock && !flat ? 2.0 * tanh((pointer.y - track.midY) / 18) : 0
    let visibleX = min(bounds.width - w / 2, max(w / 2, x))
    let rect = CGRect(x: visibleX - w / 2, y: track.midY - h / 2 + dy, width: w, height: h)
    let radius = days ? 22 + 5 * lift : h / 2
    let shape = path(rect, radius)
    if lift > 0.01 {
      for i in 1...3 {
        let d = CGFloat(i) * 1.1 * lift
        stroke(
          path(rect.insetBy(dx: -d, dy: -d).offsetBy(dx: 0, dy: -0.45 * d), radius + d), shadow,
          (0.12 - 0.029 * CGFloat(i)) * lift, 1.35)
      }
    }
    g.saveGState()
    g.addPath(shape)
    g.clip()
    if lift > 0.01, let image = warp(rect, radius: radius, velocity: v) {
      g.draw(image, in: rect)
    } else {
      wash(shape, backdrop, 1)
      if days, let litTicks { g.draw(litTicks, in: track) }
    }
    let washAlpha: CGFloat = days ? 0.083 : (dock ? 0.115 : 0.086)
    wash(shape, tint, (dark ? 1.16 : 1) * washAlpha * (1 - lift * 0.89))
    if lift > 0.01 {
      gradient(
        shape, rect, light.withAlphaComponent(lift * (dark ? 0.145 : 0.26)),
        shadow.withAlphaComponent(lift * 0.044))
      halo(CGPoint(x: x - w * 0.22 + v * 12, y: rect.maxY + 1), h * 0.59, lift * 0.34)
      stroke(shape, shadow, 0.086 * lift, 6)
      stroke(shape, light, 0.27 * lift, 3.1)
    }
    g.restoreGState()
    stroke(shape, tint, (1 - lift) * 0.21, 0.8)
    if lift > 0.01 {
      stroke(shape, shadow, 0.16 * lift, 1.4)
      let rim = path(rect.insetBy(dx: 0.82, dy: 0.82), radius - 0.82)
      stroke(rim, light, lift * 0.28, 1.1)
      g.saveGState()
      g.addPath(rim)
      g.setLineWidth(1.55)
      g.replacePathWithStrokedPath()
      g.clip()
      halo(CGPoint(x: x - w * 0.25 + v * 14, y: rect.maxY), w * 0.52, lift)
      halo(CGPoint(x: x + w * 0.36 - v * 8, y: rect.minY), w * 0.45, lift * 0.94)
      g.restoreGState()
    }
    if let normal, let lit {
      // Scale a whole word and symbol together. The moving edge can cross Korean
      // glyphs without splitting, blurring or hiding them.
      for i in spec.cells.indices {
        let cx = center(i)
        let distance = abs(cx - x) / step
        let near = max(0, 1 - distance * 1.55)
        let zoom = 1 + 0.128 * lift * near * near * (3 - 2 * near)
        let accent = i == segment(x)
        g.saveGState()
        g.translateBy(x: cx, y: track.midY)
        g.scaleBy(x: zoom, y: zoom)
        g.translateBy(x: -cx, y: -track.midY)
        g.clip(to: CGRect(x: cx - step / 2, y: track.minY, width: step, height: track.height))
        g.interpolationQuality = zoom == 1 ? .none : .low
        g.draw(accent ? lit : normal, in: track)
        g.restoreGState()
      }
    }
  }
}
