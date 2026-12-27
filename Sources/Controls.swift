import AppKit
import SwiftUI

// A conditional SwiftUI field can receive the focus request before it is mounted.
// Wait for the field to have a window, and only refocus on an explicit request.
struct SearchInput: NSViewRepresentable {
  let placeholder: String
  @Binding var query: String
  let request: Int
  let cancel: () -> Void
  func makeNSView(context: Context) -> Field {
    let f = Field()
    f.delegate = f
    f.isBordered = false
    f.drawsBackground = false
    f.focusRingType = .none
    f.font = .systemFont(ofSize: 15)
    f.textColor = .labelColor
    f.lineBreakMode = .byClipping
    f.usesSingleLineMode = true
    f.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    return f
  }
  func updateNSView(_ field: Field, context: Context) {
    field.placeholderString = placeholder
    field.setAccessibilityLabel(placeholder)
    if field.stringValue != query && field.currentEditor() == nil { field.stringValue = query }
    field.onChange = { query = $0 }
    field.cancel = cancel
    if field.request != request {
      field.request = request
      field.activate()
    }
  }
  final class Field: NSTextField, NSTextFieldDelegate {
    var request = -1
    var onChange: (String) -> Void = { _ in }
    var cancel: () -> Void = {}
    override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      if window != nil { activate() }
    }
    func activate() {
      DispatchQueue.main.async { [weak self] in
        guard let self, let window = self.window, window.attachedSheet == nil else { return }
        window.makeFirstResponder(self)
        self.selectText(nil)
      }
    }
    func controlTextDidChange(_ obj: Notification) { onChange(stringValue) }
    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector)
      -> Bool
    {
      if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
        cancel()
        return true
      }
      return false
    }
  }
}

// Keep one AppKit mouse target from down through up. File scanning and selection
// both refresh SwiftUI. Never keep a gesture closure from before a scan completed.
struct RangeInput: NSViewRepresentable {
  var enabled: Bool
  let changed: (CGFloat) -> Void
  let ended: () -> Void
  let hover: (CGFloat?) -> Void
  func makeNSView(context: Context) -> Catcher { Catcher(frame: .zero) }
  func updateNSView(_ view: Catcher, context: Context) { view.owner = self }
  final class Catcher: NSView {
    var owner: RangeInput?
    private var tracking: NSTrackingArea?
    private var held = false
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func updateTrackingAreas() {
      super.updateTrackingAreas()
      if let tracking { removeTrackingArea(tracking) }
      let area = NSTrackingArea(
        rect: .zero,
        options: [.activeInKeyWindow, .mouseEnteredAndExited, .mouseMoved, .inVisibleRect],
        owner: self)
      tracking = area
      addTrackingArea(area)
    }
    private func location(_ event: NSEvent) -> CGFloat {
      convert(event.locationInWindow, from: nil).x
    }
    override func mouseEntered(with event: NSEvent) { mouseMoved(with: event) }
    override func mouseMoved(with event: NSEvent) { if !held { owner?.hover(location(event)) } }
    override func mouseExited(with event: NSEvent) { if !held { owner?.hover(nil) } }
    override func mouseDown(with event: NSEvent) {
      guard owner?.enabled == true else { return }
      held = true
      owner?.changed(location(event))
    }
    override func mouseDragged(with event: NSEvent) {
      if held && owner?.enabled == true { owner?.changed(location(event)) }
    }
    override func mouseUp(with event: NSEvent) {
      guard held else { return }
      mouseDragged(with: event)
      held = false
      owner?.ended()
    }
  }
}
