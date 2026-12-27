import AppKit
import SwiftUI

struct Journal: View {
  @ObservedObject var m: Model
  @LocalState var calendar = false
  @Environment(\.accessibilityReduceMotion) var reduce
  private func shift(_ n: Int) {
    withAnimation(reduce ? nil : .spring(response: 0.34, dampingFraction: 0.88)) {
      m.rightEdge = min(midnight(.now), offsetDay(m.rightEdge, n))
      m.jump(offsetDay(m.day, n))
    }
  }
  func hits(_ day: Date) -> [DayBook.Hit] {
    m.book.hits(day).filter { m.agent == nil || $0.session.agent == m.agent }
  }
  var body: some View {
    VStack(spacing: 0) {
      HStack(alignment: .center, spacing: 9) {
        Button {
          calendar.toggle()
        } label: {
          HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(
              stamp(
                m.day,
                clock.isDate(m.day, equalTo: .now, toGranularity: .year) ? "M월 d일" : "yyyy년 M월 d일")
            ).font(.system(size: 30, weight: .bold)).tracking(-0.85)
            Text(stamp(m.day, "EEEE")).font(.system(size: 16, weight: .medium)).foregroundStyle(
              .secondary)
            Image(systemName: "chevron.down").font(.system(size: 10, weight: .semibold))
              .foregroundStyle(.tertiary)
          }.contentShape(Rectangle())
        }.buttonStyle(.plain).help("달력에서 날짜 선택").popover(isPresented: $calendar) {
          DatePicker(
            "",
            selection: Binding(
              get: { m.day },
              set: {
                m.jump($0)
                calendar = false
              }), in: ...Date(), displayedComponents: .date
          ).datePickerStyle(.graphical).labelsHidden().padding(10)
        }
        Spacer()
        HStack(spacing: 5) {
          RoundButton("chevron.left", "지난 7일") { shift(-7) }
          Button("오늘") {
            withAnimation {
              m.rightEdge = midnight(.now)
              m.jump(.now)
            }
          }.font(.system(size: 13.5, weight: .semibold)).buttonStyle(.plain).help("오늘로  ⌘T")
          RoundButton("chevron.right", "다음 7일") { shift(7) }.disabled(m.rightEdge >= midnight(.now))
            .opacity(m.rightEdge >= midnight(.now) ? 0.26 : 1)
        }
      }.padding(.top, 10)
      WeekStrip(m: m).frame(height: 105).padding(.vertical, 16)
      HStack(spacing: 5) {
        Text("대화").font(.system(size: 14, weight: .semibold))
        Text("\(hits(m.day).count)").font(.system(size: 14, weight: .medium)).foregroundStyle(
          .secondary
        ).monospacedDigit()
        Spacer()
        Menu {
          Button("모든 앱") { m.agent = nil }
          Divider()
          ForEach(Agent.allCases) { a in Button(a.rawValue) { m.agent = a } }
        } label: {
          Text(m.agent?.rawValue ?? "모든 앱").font(.system(size: 12.5, weight: .medium))
        }.menuStyle(.borderlessButton).tint(.secondary).fixedSize()
      }.frame(height: 36)
      Hairline()
      ScrollView {
        LazyVStack(spacing: 0) {
          let items = hits(m.day)
          if items.isEmpty {
            HStack {
              Text("이날 기록된 대화가 없습니다.").foregroundStyle(.secondary)
              Spacer()
              if let d = m.book.days.first(where: { $0 < m.day && !hits($0).isEmpty }) {
                Button("직전 기록으로 이동") { m.jump(d) }.buttonStyle(.link)
              }
            }.frame(height: 70)
          }
          ForEach(items) { hit in JournalRow(m: m, s: hit.session, date: hit.date) }
          ForEach(m.book.days.filter { $0 < m.day }.prefix(18), id: \.self) { day in
            let group = hits(day)
            if !group.isEmpty {
              Button {
                withAnimation { m.jump(day) }
              } label: {
                HStack(spacing: 6) {
                  Text(stamp(day, "M월 d일 EEEE")).font(.system(size: 13, weight: .semibold))
                  Image(systemName: "arrow.up.left").font(.system(size: 10))
                  Spacer()
                }.foregroundStyle(.secondary).padding(.top, 22).padding(.bottom, 10).contentShape(
                  Rectangle())
              }.buttonStyle(.plain)
              Hairline()
              ForEach(group) { hit in JournalRow(m: m, s: hit.session, date: hit.date) }
            }
          }
        }.padding(.bottom, 104)
      }.id(m.day).scrollIndicators(.hidden)
    }
  }
}

struct WeekStrip: View {
  @ObservedObject var m: Model
  var body: some View {
    let dates = (0..<7).map { offsetDay(m.rightEdge, $0 - 6) }
    let cells = dates.map { date in
      RailCell(
        name: stamp(date, "E"), day: stamp(date, "d"), bins: m.book.byDay[date]?.bins ?? [],
        label: stamp(date, "M월 d일 EEEE") + " 대화 \(m.book.byDay[date]?.last.count ?? 0)개")
    }
    LiquidRail(
      cells: cells, kind: .days, index: dates.firstIndex(of: m.day) ?? 6,
      preview: { m.jump(dates[$0]) }
    ) { m.jump(dates[$0]) }
    .help("좌우로 드래그하거나 방향키로 날짜를 이동합니다. 눈금 하나는 한 시간입니다.")
  }
}

struct DayTicks: View {
  var bins: [Int], active: Bool, dark: Bool
  var body: some View {
    Canvas { c, sz in
      let unit = sz.width / 24
      for i in 0..<24 {
        let n = bins.indices.contains(i) ? bins[i] : 0
        let h = n == 0 ? (i % 6 == 0 ? 9.0 : 4.5) : min(42, 12 + log2(Double(n) + 1) * 5.4)
        let w = max(1.4, min(3, unit * 0.62))
        let r = CGRect(
          x: (Double(i) + 0.5) * unit - w / 2, y: (sz.height - h) / 2, width: w, height: h)
        let color = active ? Color.vermilion : (dark ? Color.white : Color.black)
        let a = n == 0 ? (active ? 0.35 : 0.16) : (active ? 1 : 0.60)
        c.fill(Path(roundedRect: r, cornerRadius: w / 2), with: .color(color.opacity(a)))
      }
    }
  }
}
struct JournalRow: View {
  @ObservedObject var m: Model
  let s: Session, date: Date
  var compactDate = true
  @LocalState var hover = false
  var body: some View {
    let latest = midnight(date) == midnight(s.date)
    let live = s.phase.live && latest
    Button {
      m.present(s, on: compactDate ? date : nil)
    } label: {
      HStack(spacing: 14) {
        Text(stamp(date, compactDate ? "HH:mm" : "MM.dd")).font(
          .system(size: 12, weight: .regular, design: .monospaced)
        ).foregroundStyle(.secondary).frame(width: 51, alignment: .leading)
        AgentIcon(agent: s.agent, size: 33)
        VStack(alignment: .leading, spacing: 4) {
          Text(m.name(s)).font(.system(size: 15, weight: .medium)).lineLimit(1)
          HStack(spacing: 6) {
            Text(s.agent.rawValue)
            if let p = m.project(for: s) {
              Text("·")
              Text(p.name)
            }
          }.font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
        }
        Spacer(minLength: 7)
        if live {
          if s.phase == .ask {
            Text("확인 필요").foregroundStyle(Color.coral)
          } else {
            Signal(active: true)
            Elapsed(date: s.start)
          }
        } else if latest && (s.phase == .failed || s.phase == .stopped) {
          Text(s.phase.rawValue).font(.system(size: 12)).foregroundStyle(.secondary)
        }
        Image(systemName: "chevron.right").font(.system(size: 11, weight: .medium)).foregroundStyle(
          .tertiary
        ).offset(x: hover ? 2 : 0)
      }.padding(.horizontal, 9).frame(height: 67).contentShape(Rectangle())
    }.buttonStyle(Hover(radius: 13)).onHover { hover = $0 }
      .contextMenu {
        Button("대화 열기") { m.present(s, on: compactDate ? date : nil) }
        Button("제목 복사") { copyText(m.name(s)) }
        if !s.path.isEmpty { Button("Finder에서 보기") { reveal(URL(fileURLWithPath: s.path)) } }
      }
  }
}
