import AppKit
import SwiftUI

extension Color {
  static let vermilion = Color(0xfa552d)
  static let coral = Color(
    nsColor: NSColor(name: nil) { a in
      a.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        ? NSColor(srgbRed: 1, green: 0.415, blue: 0.23, alpha: 1)
        : NSColor(srgbRed: 0.825, green: 0.205, blue: 0.067, alpha: 1)
    })
}
// A single helix projected onto the menu bar, the top window and the app tile.
struct ThreadMark: View {
  var size: CGFloat = 24
  var color: Color = .vermilion
  var body: some View {
    Canvas { c, _ in
      c.scaleBy(x: size / 100, y: size / 100)
      func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
      let segs: [(CGPoint, CGPoint, CGPoint, CGPoint)] = [
        (pt(24, 19), pt(49, 5), pt(86, 7), pt(82, 26)),
        (pt(82, 26), pt(77, 46), pt(19, 69), pt(15, 48)),
        (pt(15, 48), pt(11, 27), pt(85, 27), pt(83, 52)),
        (pt(83, 52), pt(81, 72), pt(14, 96), pt(17, 76)),
        (pt(17, 76), pt(19, 61), pt(58, 56), pt(76, 81)),
      ]
      func segment(_ index: Int, _ start: CGPoint, _ end: CGPoint, _ colors: [Color]) {
        var p = Path()
        let v = segs[index]
        p.move(to: v.0)
        p.addCurve(to: v.3, control1: v.1, control2: v.2)
        c.stroke(
          p, with: .linearGradient(Gradient(colors: colors), startPoint: start, endPoint: end),
          style: StrokeStyle(lineWidth: 12.5, lineCap: .round))
      }
      let deep = Color(0xad1c09)
      let pale = Color(0xff8543)
      segment(2, pt(15, 48), pt(83, 52), [color, deep, color, pale, color, deep, color])
      segment(4, pt(17, 76), pt(76, 81), [color, deep, deep, deep, color])
      segment(0, pt(25, 15), pt(79, 16), [Color(0xee3514), pale, pale, color])
      segment(1, pt(78, 26), pt(17, 50), [color, Color(0xff6834), pale, color])
      segment(3, pt(80, 52), pt(21, 76), [color, Color(0xff6c36), pale, color])
    }.frame(width: size, height: size)
  }
}
struct AppMark: View {
  var body: some View {
    GeometryReader { g in
      let w = g.size.width
      let tile = RoundedRectangle(cornerRadius: w * 0.236, style: .continuous)
      ZStack {
        tile.fill(
          LinearGradient(
            colors: [Color(0xffffff), Color(0xfbfaf8), Color(0xeae8e6)], startPoint: .top,
            endPoint: .bottom))
        tile.strokeBorder(
          LinearGradient(colors: [.white, Color(0xe3dfde)], startPoint: .top, endPoint: .bottom),
          lineWidth: w * 0.012)
        ThreadMark(size: w * 0.783).rotationEffect(.degrees(-7)).shadow(
          color: Color(0x9b2004, 0.19), radius: w * 0.023, y: w * 0.024
        ).shadow(color: Color(0xb9411f, 0.08), radius: w * 0.06, y: w * 0.035)
      }
    }.aspectRatio(1, contentMode: .fit)
  }
}
