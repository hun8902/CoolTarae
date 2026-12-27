import AppKit
import SwiftUI

// The compositor animates just four small bars. No periodic view-tree updates.
struct Signal: View {
  var active: Bool
  @Environment(\.accessibilityReduceMotion) private var reduce
  var body: some View {
    PulseView(active: active && !reduce).frame(width: 16, height: 18)
      .allowsHitTesting(false).accessibilityHidden(true)
  }
}
private struct PulseView: NSViewRepresentable {
  let active: Bool
  func makeNSView(context: Context) -> BarView { BarView(frame: .zero) }
  func updateNSView(_ view: BarView, context: Context) { view.running = active }
  final class BarView: NSView {
    private let bars = (0..<4).map { _ in CALayer() }
    var running = false { didSet { if running != oldValue { updateAnimations() } } }
    override init(frame: NSRect) {
      super.init(frame: frame)
      wantsLayer = true
      for (i, bar) in bars.enumerated() {
        bar.backgroundColor = NSColor(srgbRed: 0.98, green: 0.33, blue: 0.18, alpha: 1).cgColor
        bar.cornerRadius = 1.25
        bar.bounds.size = CGSize(width: 2.5, height: [7, 14, 10, 6][i])
        bar.position = CGPoint(x: 1.5 + CGFloat(i) * 4.3, y: 9)
        layer?.addSublayer(bar)
      }
    }
    required init?(coder: NSCoder) { nil }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      updateAnimations()
    }
    private func updateAnimations() {
      for (i, bar) in bars.enumerated() {
        bar.removeAnimation(forKey: "pulse")
        if running && window != nil {
          let a = CABasicAnimation(keyPath: "bounds.size.height")
          a.fromValue = 4
          a.toValue = 15
          a.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
          a.duration = 0.45
          a.autoreverses = true
          a.repeatCount = .infinity
          a.timeOffset = Double(i) * 0.21
          bar.add(a, forKey: "pulse")
        }
      }
    }
  }
}
