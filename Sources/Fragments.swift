import AppKit
import SwiftUI

struct Vitals: View {
  @ObservedObject var m: Model
  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack {
        Text("이 Mac").font(.headline)
        Spacer()
        TimelineView(.periodic(from: .now, by: 5)) { _ in
          Text("CPU \(Int(m.stats.cpu*100))%    RAM \(Int(m.stats.ram*100))%").monospacedDigit()
        }
        .foregroundStyle(.secondary)
      }
      Divider()
      Text("최근 7일 · 마지막 활동 기준").foregroundStyle(.secondary)
      ForEach(Agent.allCases) { a in
        HStack {
          AgentIcon(agent: a, size: 24)
          Text(a.rawValue)
          Spacer()
          Text("대화 \(m.feed.recent.filter{$0.agent==a}.count)개").foregroundStyle(.secondary)
        }
      }
      if let l = m.feed.limit {
        Text("Codex  \(l.percent)% 사용 · \(stamp(l.reset)) 갱신").font(.caption).foregroundStyle(
          .secondary)
      }
    }.padding(20).frame(width: 285)
  }
}
struct ProjectIcon: View {
  let p: Project
  var size: CGFloat = 32
  var body: some View {
    let app = URL(fileURLWithPath: "/Applications").appendingPathComponent(p.name + ".app")
    Group {
      if exists(app) {
        Image(nsImage: NSWorkspace.shared.icon(forFile: app.path)).resizable().interpolation(.high)
      } else {
        let symbol =
          p.kind.contains("Android")
          ? "smartphone" : p.kind == "Swift" ? "swift" : p.kind == "Web" ? "globe" : "folder.fill"
        Image(systemName: symbol).font(.system(size: size * 0.66, weight: .regular))
          .foregroundStyle(p.kind == "Swift" ? Color.coral : Color.accentColor)
      }
    }.frame(width: size, height: size)
  }
}
struct Inspector: View {
  @ObservedObject var m: Model
  let s: Session
  @LocalState var showFiles = false
  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack {
        AgentIcon(agent: s.agent, size: 29)
        Text(s.agent.rawValue).font(.headline)
        if s.phase.live && (m.readingDay == nil || midnight(m.readingDay!) == midnight(s.date)) {
          Dot(color: .sea)
          Elapsed(date: s.start)
        } else if let d = m.readingDay {
          Text(stamp(d, "M월 d일")).foregroundStyle(.secondary)
        } else {
          Text(s.phase.rawValue).foregroundStyle(.secondary)
        }
        Spacer()
        Button {
          copyText("\(s.agent.rawValue) · \(s.title)\n\(s.path)\n\(s.id)")
        } label: {
          Image(systemName: "doc.on.doc")
        }.buttonStyle(.plain).help("작업 정보 복사")
      }
      Text(m.name(s)).font(.system(size: 22, weight: .semibold)).lineLimit(2).textSelection(
        .enabled)
      HStack {
        if !s.path.isEmpty { PathButton(path: s.path) }
        Spacer()
        if m.readingDay != nil {
          Button("최근 대화 보기") {
            m.readingDay = nil
            m.inspect(s)
          }.font(.caption).buttonStyle(.link)
        }
      }
      Divider()
      ScrollView {
        LazyVStack(alignment: .leading, spacing: 19) {
          if !m.log.files.isEmpty {
            DisclosureGroup("파일 수정 기록 \(m.log.files.count)개", isExpanded: $showFiles) {
              ForEach(m.log.files, id: \.self) { path in PathButton(path: path) }
            }
          }
          if m.log.notes.isEmpty { Info("로컬 기록에서 대화 본문을 찾을 수 없습니다.") }
          ForEach(m.log.notes) { entry in Note(entry: entry) }
        }.frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 6)
      }.scrollIndicators(.hidden)
      HStack(spacing: 10) {
        if let p = m.projects.first(where: { $0.matches(s.matchText) }) {
          Action(p.name, "folder") { m.open(p) }
        }
        Spacer()
        if let app = s.agent.app {
          Action(s.agent.rawValue + " 열기", "arrow.up.forward.app") { NSWorkspace.shared.open(app) }
        }
      }
    }
  }
}
struct Note: View {
  let entry: Trail.Entry
  @LocalState var more = false
  var body: some View {
    VStack(alignment: .leading, spacing: 7) {
      HStack(spacing: 10) {
        Text(entry.role).font(.system(size: 12.5, weight: .semibold))
        Text(stamp(entry.stamp)).font(.system(size: 11.5)).foregroundStyle(.secondary)
      }
      Text(entry.value).lineLimit(more ? nil : 5).font(.system(size: 14)).lineSpacing(4)
        .textSelection(.enabled)
      if entry.value.count > 125 || entry.value.components(separatedBy: "\n").count > 5 {
        Button(more ? "접기" : "더 보기") { more.toggle() }.buttonStyle(.link).font(.caption)
      }
    }
  }
}
struct PathButton: View {
  let path: String
  var body: some View {
    Button {
      reveal(URL(fileURLWithPath: path))
    } label: {
      HStack(spacing: 5) {
        Image(systemName: "folder")
        Text(local(path)).lineLimit(1).truncationMode(.middle)
        Image(systemName: "arrow.up.right").font(.system(size: 9))
      }
      .font(.system(size: 12)).foregroundStyle(.secondary)
    }.buttonStyle(.plain).help(path)
  }
}
