import AppKit
import SwiftUI

struct Detail: View {
  @ObservedObject var m: Model
  var p: Project
  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack(spacing: 24) {
        GlassTabs(labels: ["대화", "Git 변경", "빌드", "스냅샷"], index: m.projectTab) { i in
          m.projectTab = i
        }.frame(width: 329)
        Spacer()
        if m.projectTab == 2 && (m.scanning || m.checking) { ProgressView().controlSize(.small) }
      }
      Hairline().padding(.top, 3)
      ScrollView {
        LazyVStack(alignment: .leading, spacing: 11) {
          switch m.projectTab {
          case 0: activity
          case 1: changes
          case 2: builds
          default: snapshots
          }
        }.frame(maxWidth: .infinity, alignment: .leading).padding(.top, 10).padding(.bottom, 100)
      }.id(m.projectTab).scrollIndicators(.hidden)
    }
  }
  @ViewBuilder var activity: some View {
    let related = m.related(p)
    if m.collisions.contains(p) {
      Label("여러 AI가 이 프로젝트를 동시에 다루고 있을 수 있습니다.", systemImage: "exclamationmark.triangle")
        .foregroundStyle(.orange)
    }
    if related.isEmpty {
      ContentUnavailableView(
        "관련 대화 없음", systemImage: "bubble.left.and.bubble.right",
        description: Text("이 폴더와 연결되는 제목이나 경로를 찾지 못했습니다."))
    }
    ForEach(related) { s in JournalRow(m: m, s: s, date: s.date, compactDate: false) }
  }
  @ViewBuilder var changes: some View {
    if m.history.hasGit {
      Box("변경 파일 \(m.history.changes.count)개", "square.and.pencil") {
        if m.history.changes.isEmpty {
          Info("수정된 파일이 없습니다.")
        } else {
          Text(m.history.changes.prefix(150).joined(separator: "\n")).font(
            .system(size: 12, design: .monospaced)
          ).lineSpacing(4).textSelection(.enabled)
          if m.history.changes.count > 150 { Info("처음 150개만 표시합니다.") }
        }
      }
      Box("최근 커밋", "clock.arrow.circlepath") { ForEach(m.history.commits, id: \.self) { Info($0) } }
    } else {
      Info("이 폴더에서 Git 이력을 찾지 못했습니다. 스냅샷 탭에서 현재 소스를 저장할 수 있습니다.")
    }
  }
  @ViewBuilder var builds: some View {
    if let v = m.versions[p.id] {
      Box("최근 APK  ·  \(v.name) (\(v.code))", "shippingbox") {
        HStack {
          Info(v.pkg)
          Spacer()
          Action("기기 버전 확인", "iphone.and.arrow.forward") { m.checkDevice(v) }
        }
        if !m.device.isEmpty { Info(m.device) }
      }
    }
    if m.library.builds(p).isEmpty {
      Info(m.scanning ? "빌드 파일을 찾고 있습니다." : "이 프로젝트와 연결된 APK 또는 AAB가 없습니다.")
    }
    ForEach(m.library.builds(p)) { f in BuildRow(m: m, f: f) }
  }

  @ViewBuilder var snapshots: some View {
    Box("소스 스냅샷", "clock.arrow.circlepath") {
      HStack {
        Toggle(
          "5분마다 변경된 소스 저장",
          isOn: Binding(get: { m.backups.contains(p.id) }, set: { _ in m.toggleBackup(p) })
        ).toggleStyle(.switch).disabled(m.saving)
        Spacer()
        Action(m.saving ? "처리 중…" : "지금 저장", "plus") { m.save(p) }.disabled(m.saving)
      }
      Info(
        "2MB 미만의 주요 코드 파일을 이 Mac에 보관합니다. 빌드, 숨김 파일, 이미지, 서명 키 등은 제외됩니다. 복원 시 별도 폴더를 만듭니다. 자동 저장은 총 25개부터 중지됩니다."
      )
      if !m.notice.isEmpty { Text(m.notice).labelStyle(13, .medium, .sky) }
    }
    ForEach(m.points) { v in
      HStack {
        Image(systemName: "archivebox").foregroundStyle(Color.sky)
        Text(stamp(v.date, "yyyy년 M월 d일  HH:mm:ss"))
        Spacer()
        Action("새 폴더에 복원", "arrow.uturn.backward") { m.restore(p, v) }.disabled(m.saving)
      }.padding(16)
    }
  }
}
