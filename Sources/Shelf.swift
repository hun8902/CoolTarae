import AppKit
import SwiftUI

struct ProjectShelf: View {
  @ObservedObject var m: Model
  @Environment(\.accessibilityReduceMotion) var reduce
  @LocalState var pointed: Int?
  @LocalState var finger: Double?
  @Namespace var selection
  var body: some View {
    let ps = m.projects
    VStack(spacing: 0) {
      HStack {
        if let p = m.detail {
          Menu {
            ForEach(ps) { project in Button(project.name) { m.open(project) } }
            Divider()
            Button("프로젝트 추가…") { m.add() }
          } label: {
            Text(p.name).font(.system(size: 28, weight: .bold)).tracking(-0.7).lineLimit(1)
          }
          .menuStyle(.borderlessButton).tint(.primary).fixedSize().frame(
            maxWidth: 390, alignment: .leading)
        } else {
          Text("프로젝트").font(.title.bold())
        }
        Spacer()
        if let p = m.detail {
          RoundButton("folder", "Finder에서 열기") { NSWorkspace.shared.open(p.root) }
          RoundButton("square.and.arrow.up", "인계 문서 저장") { m.handoff(p) }
        }
        RoundButton("plus", "프로젝트 추가  ⌘O") { m.add() }
        if let p = m.detail {
          Menu {
            Button("경로 복사") { copyText(p.id) }
            Button("기준 폴더 변경…") { m.add(p) }
            Button("목록에서 제외 (파일 유지)") { m.unlist(p) }
          } label: {
            Image(systemName: "ellipsis").font(.system(size: 16, weight: .semibold)).frame(
              width: 27, height: 32)
          }
          .menuStyle(.borderlessButton).tint(.primary).menuIndicator(.hidden).fixedSize()
        }
      }.padding(.top, 9).frame(minHeight: 46)
      if let p = m.detail {
        PathButton(path: p.id).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 4)
        GeometryReader { g in
          let step = max(76, min(104, g.size.width / Double(max(1, ps.count))))
          let center = Double(ps.firstIndex(of: p) ?? 0) * step + step / 2
          ScrollViewReader { scroll in
            ScrollView(.horizontal) {
              HStack(alignment: .bottom, spacing: 0) {
                ForEach(Array(ps.enumerated()), id: \.element.id) { idx, item in
                  let active = p == item
                  let diff = abs((finger ?? -300) - (Double(idx) + 0.5) * step)
                  let zoom = reduce ? 0.0 : max(0, 1.0 - diff / (step * 1.45))
                  VStack(spacing: 6) {
                    ProjectIcon(p: item, size: 37)
                      .scaleEffect(1.0 + 0.24 * zoom + (active ? 0.09 : 0))
                      .offset(y: -zoom * 5)
                      .opacity(active || pointed == idx ? 1 : 0.64)
                    Text(item.name).lineLimit(1).font(
                      .system(size: 11.8, weight: active ? .semibold : .regular)
                    ).foregroundStyle(active ? Color.primary : .secondary)
                    ZStack {
                      Color.clear
                      if active {
                        Capsule().fill(Color.coral).matchedGeometryEffect(
                          id: "selected", in: selection)
                      }
                    }.frame(width: 18, height: 2.7)
                  }.frame(width: step, height: 95, alignment: .bottom).contentShape(Rectangle()).id(
                    item.id
                  )
                  .onTapGesture {
                    withAnimation(reduce ? nil : .spring(response: 0.3, dampingFraction: 0.86)) {
                      m.open(item)
                    }
                  }
                  .accessibilityElement(children: .ignore).accessibilityLabel(item.name)
                  .accessibilityAddTraits(.isButton).accessibilityAction { m.open(item) }
                }
              }.frame(minWidth: g.size.width, alignment: .center)
                .onContinuousHover { v in
                  if case .active(let pt) = v {
                    finger = pt.x
                    pointed = Int(pt.x / step)
                  } else {
                    finger = nil
                    pointed = nil
                  }
                }
            }.scrollIndicators(.hidden)
              .onChange(of: center) { _, _ in
                withAnimation(reduce ? nil : .easeOut(duration: 0.25)) {
                  scroll.scrollTo(p.id, anchor: .center)
                }
              }
          }
        }.frame(height: 101).padding(.bottom, 8)
        Detail(m: m, p: p).id(p.id)
      } else {
        Spacer()
        Action("폴더 추가", "plus") { m.add() }
        Spacer()
      }
    }
  }
}
