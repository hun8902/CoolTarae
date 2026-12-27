import AppKit
import SwiftUI

struct Box<Content: View>: View {
  let title: String, icon: String
  @ViewBuilder let content: Content
  init(_ title: String, _ icon: String, @ViewBuilder _ block: () -> Content) {
    self.title = title
    self.icon = icon
    self.content = block()
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      Label(title, systemImage: icon).labelStyle(16, .semibold)
      content
    }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 5).padding(.vertical, 12)
  }
}
struct Info: View {
  var text: String
  init(_ s: String) { text = s }
  var body: some View {
    Text(text).labelStyle(13, .regular, .dim).lineSpacing(4).fixedSize(
      horizontal: false, vertical: true
    ).textSelection(.enabled)
  }
}
struct BuildRow: View {
  @ObservedObject var m: Model
  let f: Artifact
  var body: some View {
    HStack(spacing: 12) {
      Image(systemName: f.apk ? "shippingbox.fill" : "archivebox.fill").labelStyle(
        17, .regular, .dim)
      VStack(alignment: .leading, spacing: 5) {
        Text(f.name).labelStyle(13, .medium).lineLimit(1).truncationMode(.middle)
        Text(local(f.id)).labelStyle(11.5, .regular, .dim).lineLimit(1).truncationMode(.middle)
          .help(f.id)
      }
      Spacer()
      VStack(alignment: .trailing, spacing: 4) {
        Text(bytes(f.size)).labelStyle(13, .medium)
        Text(stamp(f.date, "yy.MM.dd")).labelStyle(11, .regular, .dim)
      }
      if f.disposable {
        Action("", m.pins.contains(f.id) ? "lock.fill" : "lock.open") { m.pin(f) }.disabled(
          m.moving
        ).help("정리 대상에서 보호하거나 해제")
      } else {
        Image(systemName: "lock.fill").foregroundStyle(Color.dim).frame(width: 32).help(
          "보호된 위치 또는 배포 파일")
      }
      Action("", "folder") { reveal(f.url) }.help("Finder에서 보기")
    }.padding(.horizontal, 6).padding(.vertical, 8)
  }
}
