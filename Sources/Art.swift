import AppKit
import SwiftUI

typealias LocalState<T> = SwiftUI.State<T>

extension Color {
  init(_ h: Int, _ alpha: Double = 1) {
    self.init(
      .sRGB, red: Double(h >> 16 & 255) / 255, green: Double(h >> 8 & 255) / 255,
      blue: Double(h & 255) / 255, opacity: alpha)
  }
  static let sky = Color(nsColor: .controlAccentColor), dim = Color(nsColor: .secondaryLabelColor),
    ink = Color(nsColor: .labelColor), sea = Color(nsColor: .systemGreen),
    violet = Color(nsColor: .systemIndigo)
}
extension Agent {
  var tint: Color {
    switch self {
    case .codex: return .sky
    case .claude: return Color(0xff997b)
    case .gemini: return .violet
    }
  }
}
extension Phase {
  var tint: Color {
    switch self {
    case .busy: return .sea
    case .ask: return .orange
    case .failed: return Color(0xff8982)
    case .stopped, .updated: return .dim
    default: return .dim
    }
  }
}
struct AgentIcon: View {
  var agent: Agent
  var size: CGFloat = 24
  var body: some View {
    Image(nsImage: appIcons[agent]!).resizable().interpolation(.high).frame(
      width: size, height: size)
  }
}

extension View {
  func labelStyle(_ size: CGFloat = 13, _ weight: Font.Weight = .regular, _ color: Color = .ink)
    -> some View
  { font(.system(size: size, weight: weight)).foregroundStyle(color) }
  func tagStyle(_ color: Color) -> some View {
    labelStyle(11.5, .medium, color).padding(.horizontal, 9).padding(.vertical, 4).background(
      color.opacity(0.12), in: Capsule())
  }
}
struct Hover: ButtonStyle {
  var fill: Color = .clear
  var radius: CGFloat = 10
  func makeBody(configuration: Configuration) -> some View {
    Inner(config: configuration, fill: fill, radius: radius)
  }
  struct Inner: View {
    let config: ButtonStyleConfiguration, fill: Color, radius: CGFloat
    @LocalState var over = false
    @Environment(\.accessibilityReduceMotion) var reduced
    var body: some View {
      config.label.contentShape(Rectangle()).background(
        fill, in: RoundedRectangle(cornerRadius: radius)
      ).background(.primary.opacity(over ? 0.055 : 0), in: RoundedRectangle(cornerRadius: radius))
        .background {
          if radius >= 16 && (over || config.isPressed) {
            Circle().fill(.primary.opacity(0.04))
              .overlay(Circle().strokeBorder(.primary.opacity(0.08), lineWidth: 0.7))
          }
        }
        .scaleEffect(
          reduced
            ? 1
            : config.isPressed ? (radius >= 16 ? 0.915 : 0.976) : over && radius >= 16 ? 1.06 : 1
        )
        .onHover { over = $0 }
        .animation(reduced ? nil : .easeOut(duration: 0.14), value: over)
        .animation(
          reduced ? nil : .spring(response: 0.23, dampingFraction: 0.74), value: config.isPressed)
    }
  }
}
struct Dot: View {
  var color: Color
  var size: CGFloat = 7
  var body: some View {
    Circle().fill(color).frame(width: size, height: size).shadow(
      color: color.opacity(0.44), radius: 4)
  }
}
// Untinted interactive glass. Keep the label and its backing in the same
// color scheme, even inside a sheet with an inherited accent.
struct Action: View {
  let title: String, icon: String, block: () -> Void
  @Environment(\.colorScheme) private var scheme
  @Environment(\.accessibilityReduceTransparency) private var solid
  init(_ title: String, _ icon: String, _ block: @escaping () -> Void) {
    self.title = title
    self.icon = icon
    self.block = block
  }
  var body: some View {
    let dark = scheme == .dark
    Button(action: block) {
      HStack(spacing: 7) {
        Image(systemName: icon).symbolRenderingMode(.monochrome)
        if !title.isEmpty { Text(title).lineLimit(1).truncationMode(.middle) }
      }
      .font(.system(size: 13, weight: .semibold))
      .foregroundStyle(dark ? Color(0xfafafc) : Color(0x17181b))
      .padding(.horizontal, title.isEmpty ? 9 : 15)
      .frame(minWidth: 32, minHeight: 32)
      .background(
        (dark ? Color(0x353537) : Color(0xf1f1f3)).opacity(solid ? 1 : 0.80), in: Capsule()
      )
      .overlay(Capsule().strokeBorder((dark ? Color.white : .black).opacity(0.12), lineWidth: 0.7))
      .glassEffect(.regular.interactive(), in: Capsule())
      .contentShape(Capsule())
    }.buttonStyle(.plain)
  }
}
struct Hairline: View {
  var body: some View {
    Rectangle().fill(Color(nsColor: .separatorColor).opacity(0.45)).frame(height: 1)
  }
}
