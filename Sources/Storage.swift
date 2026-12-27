import AppKit
import SwiftUI

struct Storage: View {
  @ObservedObject var m: Model
  var tab: Int { m.storageTab }
  var busy: Bool { m.scanning || m.checking || m.moving }
  var body: some View {
    let key = normalized(m.query)
    let queue =
      tab == 0
      ? m.pairs.filter { key.isEmpty || normalized($0.id + " " + $0.keeper.id).contains(key) } : []
    let files =
      tab == 0
      ? []
      : m.library.all.filter {
        (tab == 1 || m.pins.contains($0.id)) && (key.isEmpty || normalized($0.id).contains(key))
      }
    VStack(alignment: .leading, spacing: 0) {
      HStack(alignment: .firstTextBaseline) {
        Text(["중복 사본", "빌드 파일", "보호한 파일"][tab]).font(.system(size: 27, weight: .bold)).tracking(
          -0.7)
        Text(
          tab == 0
            ? bytes(queue.reduce(0) { $0 + $1.target.size })
            : bytes(files.reduce(0) { $0 + $1.size })
        ).font(.system(size: 24, weight: .medium, design: .rounded)).foregroundStyle(.secondary)
        Spacer()
        Text("Mac 여유 공간  " + bytes(m.library.free)).font(.system(size: 12)).foregroundStyle(
          .secondary)
        RoundButton("arrow.clockwise", "다시 검사") { m.scan() }.disabled(busy)
      }.padding(.top, 10)
      let strip = tab == 0 ? queue.map(\.target) : files
      SizeStrip(files: strip, selected: $m.selected, interactive: tab == 0 && !busy).frame(
        height: 73
      ).padding(.vertical, 12)
      HStack(spacing: 22) {
        GlassTabs(labels: ["중복 사본", "전체 파일", "보호한 파일"], index: tab) { i in
          m.storageTab = i
          m.selected = []
        }.frame(width: 287)
        Spacer()
        Text("\(strip.count)개").foregroundStyle(.secondary).monospacedDigit()
      }
      Hairline().padding(.top, 3)
      if m.library.excluded > 0 { Info("검색 위치 \(m.library.excluded)곳에서 일부 경로에 접근하지 못했습니다.") }

      if m.scanning {
        ProgressView("빌드 파일을 찾고 있습니다").frame(maxWidth: .infinity, maxHeight: .infinity)
      } else if tab == 0 {
        if busy {
          ProgressView(
            m.checking ? "파일 내용을 비교하고 있습니다" : "사본을 검증하고 있습니다"
          ).frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if queue.isEmpty {
          ContentUnavailableView("중복 사본 없음", systemImage: "checkmark.circle")
        } else {
          List(selection: $m.selected) {
            ForEach(queue) { pair in
              HStack(spacing: 11) {
                Button {
                  if m.selected.contains(pair.id) {
                    m.selected.remove(pair.id)
                  } else {
                    m.selected.insert(pair.id)
                  }
                } label: {
                  Image(
                    systemName: m.selected.contains(pair.id) ? "checkmark.circle.fill" : "circle"
                  ).font(.system(size: 17)).frame(width: 20, height: 26)
                }.buttonStyle(.plain)
                VStack(alignment: .leading, spacing: 5) {
                  Text(pair.target.name).font(.system(size: 13.5, weight: .medium)).lineLimit(1)
                    .truncationMode(.middle)
                  location(pair.target, "사본")
                  location(pair.keeper, "보존")
                }
                Spacer(minLength: 3)
                Text(bytes(pair.target.size)).font(.system(size: 12)).monospacedDigit()
                Button {
                  m.pin(pair.target)
                } label: {
                  Image(systemName: "lock").frame(width: 24, height: 28)
                }.buttonStyle(.plain).help("사본 보호")
              }.padding(.vertical, 8).tag(pair.id).listRowSeparator(.hidden)
                .contextMenu {
                  Button("Finder에서 사본 보기") { reveal(pair.target.url) }
                  Button("보존본 보기") { reveal(pair.keeper.url) }
                  Button("보호") { m.pin(pair.target) }
                }
            }
          }.listStyle(.inset).scrollContentBackground(.hidden).scrollIndicators(.hidden)
          HStack {
            Button(m.selected.isEmpty ? "전체 선택" : "선택 해제") {
              m.selected = m.selected.isEmpty ? Set(queue.map(\.id)) : []
            }.buttonStyle(.link)
            Spacer()
            if !m.selected.isEmpty {
              Text("\(m.selected.count)개  ·  \(bytes(m.selectedBytes))").monospacedDigit()
                .foregroundStyle(.secondary)
            }
            Action("휴지통으로 이동", "trash") { m.cleanup() }.disabled(m.selected.isEmpty).opacity(
              m.selected.isEmpty ? 0.45 : 1)
          }.padding(.vertical, 8)
        }
      } else {
        ScrollView {
          LazyVStack {
            ForEach(files) { f in BuildRow(m: m, f: f) }
            if files.isEmpty { Info("표시할 파일이 없습니다.").padding() }
          }
        }
      }
    }.padding(.bottom, 86).onChange(of: m.query) { _, _ in m.selected.removeAll() }
  }
  func location(_ f: Artifact, _ role: String) -> some View {
    Button {
      reveal(f.url)
    } label: {
      HStack(spacing: 5) {
        Text(role).fontWeight(.medium)
        Text(local(f.id)).lineLimit(1).truncationMode(.middle)
      }.font(.system(size: 11.5)).foregroundStyle(.secondary)
    }.buttonStyle(.plain).help(f.id)
  }
}

struct SizeStrip: View {
  let files: [Artifact]
  @Binding var selected: Set<String>
  let interactive: Bool
  @LocalState var hovering: Int?
  @LocalState var before = Set<String>()
  @LocalState var start: Int?
  @LocalState var pointer: CGFloat?
  @Environment(\.displayScale) var scale
  @Environment(\.colorScheme) var scheme
  @Environment(\.accessibilityReduceMotion) var reduced
  @Environment(\.accessibilityReduceTransparency) var opaque
  var body: some View {
    GeometryReader { g in
      let visible = Array(files.prefix(150))
      let step = g.size.width / CGFloat(max(1, visible.count))
      let top = Double(max(1, visible.map(\.size).max() ?? 1))
      VStack(alignment: .leading, spacing: 6) {
        let bars = Canvas { context, size in
          for (i, file) in visible.enumerated() {
            let h = 6 + sqrt(Double(file.size) / top) * (size.height - 6)
            let w = min(22, step * 0.72)
            let r = CGRect(
              x: (Double(i) + 0.5) * step - w / 2, y: size.height - h, width: w, height: h)
            let col =
              selected.contains(file.id)
              ? Color.vermilion : Color.primary.opacity(hovering == i ? 0.85 : 0.27)
            context.fill(Path(roundedRect: r, cornerRadius: min(4, w / 2)), with: .color(col))
          }
        }
        bars.overlay {
          if let pointer, !opaque && !reduced {
            GeometryReader { geo in
              let size = geo.size
              let width = min(82, max(62, step * 3.6))
              let x = min(size.width - width / 2, max(width / 2, pointer))
              let rect = CGRect(x: x - width / 2, y: 0, width: width, height: size.height)
              if let img = magnify(bars, size: size, rect: rect) {
                Image(decorative: img, scale: scale).resizable()
                  .frame(width: width, height: size.height).clipShape(Capsule())
                  .overlay(
                    Capsule().strokeBorder(
                      LinearGradient(
                        colors: [.white, .white.opacity(0.16), .white],
                        startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1.3)
                  )
                  .shadow(color: .black.opacity(0.22), radius: 5, y: 2)
                  .position(x: x, y: size.height / 2)
              }
            }.allowsHitTesting(false)
          }
        }.overlay {
          RangeInput(
            enabled: interactive && !visible.isEmpty,
            changed: { pos in
              guard interactive, !visible.isEmpty else { return }
              pointer = pos
              let i = min(visible.count - 1, max(0, Int(pos / step)))
              if start == nil {
                before = selected
                start = i
              }
              let first = min(start ?? i, visible.count - 1)
              let keys = Set(visible[min(first, i)...max(first, i)].map(\.id))
              selected =
                before.contains(visible[first].id) ? before.subtracting(keys) : before.union(keys)
              hovering = i
            },
            ended: {
              start = nil
              pointer = nil
              hovering = nil
            },
            hover: { pos in
              hovering = pos.map { Int($0 / step) }
            })
        }
        if let i = hovering, visible.indices.contains(i) {
          Text(visible[i].name + "   " + bytes(visible[i].size)).lineLimit(1).font(.caption)
            .foregroundStyle(.secondary)
        } else {
          Text(
            interactive
              ? "막대를 드래그하면 사본이 선택됩니다. 보존본은 유지됩니다."
              : (files.count > 150 ? "앞쪽 150개 파일의 크기" : "파일 크기")
          ).font(.caption).foregroundStyle(.secondary)
        }
      }
    }
  }
  private func magnify<V: View>(_ bars: V, size: CGSize, rect: CGRect) -> CGImage? {
    let canvas = bars.frame(width: size.width, height: size.height)
      .background(scheme == .dark ? Color(0x303033) : .white)
      .environment(\.colorScheme, scheme)
    let renderer = ImageRenderer(content: canvas)
    renderer.scale = scale
    guard let img = renderer.cgImage, let layer = OpticalRail.glassBuffer(size, scale: scale) else {
      return nil
    }
    layer.scaleBy(x: scale, y: scale)
    layer.draw(img, in: CGRect(origin: .zero, size: size))
    return OpticalRail.refract(layer, rect, rect.height / 2, 1, 0, scale)
  }
}
