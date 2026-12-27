import AppKit
import SwiftUI

struct RoundButton: View {
  let symbol: String, hint: String, action: () -> Void
  init(_ sf: String, _ h: String, _ a: @escaping () -> Void) {
    symbol = sf
    hint = h
    action = a
  }
  var body: some View {
    Button(action: action) {
      Image(systemName: symbol).font(.system(size: 15, weight: .medium)).frame(
        width: 32, height: 32
      ).contentShape(Circle())
    }.buttonStyle(Hover(radius: 16)).help(hint).accessibilityLabel(hint)
  }
}
struct Wordmark: View {
  var body: some View {
    HStack(spacing: 4) {
      ThreadMark(size: 26).rotationEffect(.degrees(-7))
      Text("CoolTarae").font(.system(size: 20, weight: .bold, design: .rounded)).tracking(-0.75)
    }
  }
}
struct ContentPages: View {
  @ObservedObject var m: Model
  @Environment(\.colorScheme) var scheme
  @Environment(\.accessibilityReduceMotion) var reduced
  var motion: Animation? { reduced ? nil : .spring(response: 0.34, dampingFraction: 0.89) }
  var body: some View {
    Group {
      if m.searching && m.page != .disk {
        Results(m: m)
      } else {
        switch m.page {
        case .sessions: Journal(m: m)
        case .projects: ProjectShelf(m: m)
        case .disk: Storage(m: m)
        case .settings: EmptyView()
        }
      }
    }.frame(maxWidth: 930, maxHeight: .infinity)
      .padding(.horizontal, 46)
      .id(m.page).transition(.opacity.combined(with: .offset(y: reduced ? 0 : 6)))
      .animation(motion, value: m.page)
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .background(scheme == .dark ? Color(0x191919) : Color(0xfcfbf9))
      .tint(.coral)
      .environment(\.locale, Locale(identifier: "ko_KR"))
      .ignoresSafeArea()
  }
}
struct Root: View {
  @LocalState var backdrop = Underlay()
  @ObservedObject var m: Model
  @Environment(\.colorScheme) var scheme
  @Environment(\.accessibilityReduceMotion) var reduced
  @LocalState var info = false
  @LocalState var live = false
  @LocalState var searchRequest = 0
  @Namespace var nav
  var dark: Bool { scheme == .dark }
  var motion: Animation? { reduced ? nil : .spring(response: 0.34, dampingFraction: 0.89) }
  var body: some View {
    VStack(spacing: 0) {
      titlebar
      PagesHost(m: m, backdrop: backdrop).frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .overlay(alignment: .bottom) {
      HStack(spacing: 12) {
        if m.searching {
          HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            SearchInput(
              placeholder: m.page == .disk ? "빌드 이름과 경로 검색" : "프로젝트와 대화 검색",
              query: $m.query, request: searchRequest, cancel: closeSearch
            )
            .frame(maxWidth: .infinity).frame(height: 21)
            Button {
              closeSearch()
            } label: {
              Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary).font(
                .system(size: 17))
            }.buttonStyle(.plain).accessibilityLabel("검색 닫기").keyboardShortcut(.cancelAction)
          }.padding(.horizontal, 18).frame(width: 386, height: 52)
            .background { searchSurface }
        } else {
          dock
          Button {
            search()
          } label: {
            Image(systemName: "magnifyingglass").font(.system(size: 17, weight: .semibold))
              .foregroundStyle(dark ? Color(0xf5f5f5) : Color(0x262626))
              .frame(width: 52, height: 52).contentShape(Circle())
          }.buttonStyle(Hover(radius: 15)).help("검색  ⌘F").accessibilityLabel("검색")
            .background { searchSurface }
        }
      }.padding(.bottom, 21)
    }
    .background(dark ? Color(0x191919) : Color(0xfcfbf9))
    .tint(.coral)
    .sheet(isPresented: $m.showSettings) { Settings(m: m) }
    .sheet(isPresented: $m.previewing) {
      if let s = m.inspector { Reader(m: m, s: s) }
    }
    .background { shortcuts }
    .environment(\.locale, Locale(identifier: "ko_KR")).ignoresSafeArea()
  }
  private var searchSurface: some View {
    Capsule().fill((dark ? Color(0x303033) : .white).opacity(0.96))
      .overlay(
        Capsule().strokeBorder(
          LinearGradient(
            colors: [Color.white.opacity(dark ? 0.25 : 0.8), Color.primary.opacity(0.10)],
            startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1)
      )
      .shadow(color: .black.opacity(dark ? 0.23 : 0.14), radius: 8, y: 3)
      .matchedGeometryEffect(id: "searchSurface", in: nav)
      .allowsHitTesting(false)
  }
  func search() {
    withAnimation(motion) { m.searching = true }
    searchRequest += 1
  }
  func closeSearch() {
    withAnimation(motion) {
      m.searching = false
      m.query = ""
    }
  }
  var shortcuts: some View {
    Group {
      Button("") { search() }.keyboardShortcut("f", modifiers: .command)
      Button("") { search() }.keyboardShortcut("k", modifiers: .command)
      if !m.searching {
        Button("") { m.go(.sessions) }.keyboardShortcut("1", modifiers: .command)
        Button("") { m.go(.projects) }.keyboardShortcut("2", modifiers: .command)
        Button("") { m.go(.disk) }.keyboardShortcut("3", modifiers: .command)
        Button("") { withAnimation(motion) { m.move(-1) } }.keyboardShortcut(
          .leftArrow, modifiers: [])
        Button("") { withAnimation(motion) { m.move(1) } }.keyboardShortcut(
          .rightArrow, modifiers: [])
        Button("") {
          m.go(.sessions)
          m.jump(.now)
        }.keyboardShortcut("t", modifiers: .command)
      }
    }.frame(width: 0, height: 0).opacity(0).accessibilityHidden(true)
  }
  var titlebar: some View {
    ZStack {
      Button {
        info.toggle()
      } label: {
        Wordmark().contentShape(Rectangle())
      }.buttonStyle(.plain).help("Mac과 AI 활동").popover(isPresented: $info) { Vitals(m: m) }
      HStack(spacing: 9) {
        Spacer()
        Button {
          live.toggle()
        } label: {
          HStack(spacing: 7) {
            if !m.feed.live.isEmpty {
              Signal(active: true)
            } else {
              Image(systemName: "waveform").font(.system(size: 14)).foregroundStyle(.secondary)
            }
            if !m.feed.live.isEmpty {
              Text("\(m.feed.live.count)개 진행 중").font(.system(size: 12.5, weight: .medium))
            }
          }.padding(.horizontal, 7).frame(height: 30).contentShape(Capsule())
        }.buttonStyle(Hover(radius: 15)).help("실시간 작업").popover(isPresented: $live) {
          VStack(alignment: .leading, spacing: 13) {
            if m.feed.live.isEmpty { Text("진행 중인 작업이 없습니다.").foregroundStyle(.secondary) }
            ForEach(m.feed.live) { s in
              Button {
                live = false
                m.present(s)
              } label: {
                HStack {
                  AgentIcon(agent: s.agent)
                  Text(m.name(s)).lineLimit(1)
                  Spacer()
                  Elapsed(date: s.start)
                }
              }.buttonStyle(.plain)
            }
            Divider()
            Toggle("메뉴 막대에 작업 수와 상태 표시", isOn: $m.statusDetails)
              .toggleStyle(.switch).controlSize(.small)
          }.padding(18).frame(width: 310)
        }
        RoundButton("slider.horizontal.3", "설정  ⌘,") { m.showSettings = true }
      }.padding(.trailing, 22)
    }.frame(height: 58)
  }
  var dock: some View {
    let pages: [Page] = [.sessions, .projects, .disk]
    let icons = ["clock", "folder", "square.on.square"]
    let cells = pages.indices.map { RailCell(name: pages[$0].rawValue, symbol: icons[$0]) }
    return LiquidRail(
      cells: cells, kind: .dock, index: pages.firstIndex(of: m.page) ?? 0, source: backdrop
    ) { i in
      m.go(pages[i])
    }.frame(width: 350, height: 62)
      .background {
        Capsule().fill((dark ? Color(0x2b2b2e) : .white).opacity(0.81))
          .frame(width: 322, height: 52)
          .shadow(color: .black.opacity(dark ? 0.28 : 0.14), radius: 11, y: 4)
          .allowsHitTesting(false)
      }
      .padding(.horizontal, -14).padding(.vertical, -5)
      .help("좌우로 끌어 화면 전환  ⌘1 · ⌘2 · ⌘3")
  }
}
// Refresh the timestamp alone without relaying out the SwiftUI journal.
struct Elapsed: NSViewRepresentable {
  let date: Date
  final class ClockLabel: NSTextField {
    var start = Date()
    var timer: Timer?
    func paint() {
      let next = duration(start)
      if stringValue != next { stringValue = next }
    }
    override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      timer?.invalidate()
      timer = nil
      guard window != nil else { return }
      paint()
      let job = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] t in
        MainActor.assumeIsolated {
          guard let self, let win = self.window else {
            t.invalidate()
            return
          }
          if win.occlusionState.contains(.visible) && !self.visibleRect.isEmpty { self.paint() }
        }
      }
      job.tolerance = 0.12
      timer = job
    }
  }
  func makeNSView(context: Context) -> ClockLabel {
    let label = ClockLabel(labelWithString: duration(date))
    label.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
    label.alignment = .right
    label.textColor = .secondaryLabelColor
    return label
  }
  func updateNSView(_ label: ClockLabel, context: Context) {
    label.start = date
    label.paint()
  }
  func sizeThatFits(_ proposal: ProposedViewSize, nsView: ClockLabel, context: Context) -> CGSize? {
    CGSize(width: 68, height: 18)
  }
  static func dismantleNSView(_ label: ClockLabel, coordinator: ()) { label.timer?.invalidate() }
}
struct Reader: View {
  @ObservedObject var m: Model
  let s: Session
  @LocalState var edit = false
  @LocalState var title = ""
  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        Button {
          m.previewing = false
        } label: {
          Image(systemName: "xmark.circle.fill").font(.system(size: 18)).foregroundStyle(.secondary)
        }.buttonStyle(.plain).keyboardShortcut(.cancelAction)
        Spacer()
        if edit {
          TextField("표시할 제목", text: $title).onSubmit { save() }
          Button("저장") { save() }
        } else {
          Button("제목 편집") {
            title = m.name(s)
            edit = true
          }.buttonStyle(.link)
        }
      }
      Inspector(m: m, s: s).id(s.id)
    }.padding(24).frame(width: 650, height: 548)
  }
  func save() {
    m.setLabel(s, title)
    edit = false
  }
}
struct Results: View {
  @ObservedObject var m: Model
  var body: some View {
    let key = normalized(m.query)
    let ps = m.projects.filter { key.isEmpty || normalized($0.name + " " + $0.id).contains(key) }
    let ss = m.feed.sessions.filter {
      key.isEmpty || normalized(m.name($0) + " " + $0.path + " " + $0.agent.rawValue).contains(key)
    }
    ScrollView {
      LazyVStack(alignment: .leading, spacing: 4) {
        if !ps.isEmpty {
          MinorTitle("프로젝트")
          ForEach(ps) { p in
            Button {
              m.open(p)
            } label: {
              HStack(spacing: 12) {
                ProjectIcon(p: p, size: 26)
                Text(p.name).fontWeight(.medium)
                Spacer()
                Text(local(p.id)).lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary)
              }.padding(.horizontal, 10).frame(height: 39)
            }.buttonStyle(Hover())
          }
        }
        if !ss.isEmpty {
          MinorTitle("대화")
          ForEach(ss) { s in JournalRow(m: m, s: s, date: s.date, compactDate: false) }
        }
        if ps.isEmpty && ss.isEmpty { ContentUnavailableView.search(text: m.query) }
      }.padding(.bottom, 103)
    }.scrollIndicators(.hidden)
  }
}
struct MinorTitle: View {
  var name: String
  init(_ text: String) { name = text }
  var body: some View {
    Text(name).font(.system(size: 13, weight: .semibold)).foregroundStyle(.secondary).padding(
      .top, 17
    ).padding(.bottom, 5)
  }
}
