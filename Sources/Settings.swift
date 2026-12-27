import SwiftUI

struct Settings: View {
  @ObservedObject var m: Model
  @LocalState var tab = 0
  var body: some View {
    VStack(spacing: 14) {
      HStack {
        Wordmark()
        Spacer()
        Button("완료") { m.showSettings = false }.keyboardShortcut(.defaultAction)
      }
      GlassTabs(labels: ["기본 설정", "데이터"], index: tab, settings: true) { tab = $0 }
      if tab == 0 {
        VStack(alignment: .leading, spacing: 20) {
          HStack {
            Text("화면 모드")
            Spacer()
            GlassTabs(labels: ["시스템", "라이트", "다크"], index: m.appearance, settings: true) {
              m.appearance = $0
            }.frame(width: 240)
          }
          Divider()
          Toggle("메뉴 막대에 작업 수와 상태 표시", isOn: $m.statusDetails).toggleStyle(.switch)
          Info("창을 닫아도 메뉴 막대에 CoolTarae가 남습니다. 아이콘을 누르면 작업 목록이 열립니다.")
          Divider()
          VStack(alignment: .leading, spacing: 9) {
            ForEach(
              [
                ["기록 · 프로젝트 · 정리", "⌘1   ⌘2   ⌘3"], ["날짜 또는 프로젝트 이동", "←   →"], ["오늘로 이동", "⌘T"],
                ["검색", "⌘F"], ["다시 읽기", "⌘R"],
              ], id: \.self
            ) { row in
              HStack {
                Text(row[0])
                Spacer()
                Text(row[1]).foregroundStyle(.secondary).monospaced()
              }
            }
          }
        }.padding(.top, 12)
      } else {
        ScrollView {
          VStack(alignment: .leading, spacing: 12) {
            MinorTitle("작업 기록")
            Info(
              "로컬 Codex, Claude Code, Antigravity의 상태를 약 5초 간격으로 확인합니다. 창을 닫으면 메뉴 막대에 필요한 정보만 갱신합니다. 시간 눈금은 Codex의 요청 시작과 종료가 관측된 시간대, 다른 앱의 마지막 활동을 표시합니다. 길이는 그 시간대의 기록 건수에 따라 달라집니다."
            )
            Info(
              "대화는 제목과 경로로 연결합니다. 최근 대화 일부만 읽을 수 있고 Antigravity는 제목과 상태만 확인합니다. 응답 완료와 실제 빌드·기기 검증은 별개입니다."
            )
            MinorTitle("파일")
            Info(
              "등록한 프로젝트와 문서/Codex, android에서 APK와 AAB를 검색합니다. 동일한 APK 한 부 이상을 남기며 정리 직전에 다시 대조합니다. 외부로 파일을 전송하지 않습니다."
            )
            Info("스냅샷은 2MB 미만 소스 파일을 이 Mac에 저장합니다. 코드 안에 직접 입력한 개인정보도 남을 수 있습니다.")
            Button("기본 프로젝트 다시 표시") {
              prefs.removeObject(forKey: "hidden")
              m.reloadProjects()
              m.scan()
            }
          }
        }
      }
      Spacer(minLength: 0)
    }.padding(25).frame(width: 502, height: 482).tint(.coral)
  }
}
