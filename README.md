<p align="center"><img src="docs/assets/icon.png" width="104" alt="CoolTarae 아이콘"></p>
<h1 align="center">CoolTarae</h1>
<p align="center">Mac에 남은 AI 대화와 프로젝트 기록을 날짜별로 모아 봅니다.</p>
<p align="center">
<a href="https://hun8902.github.io/CoolTarae/">홈페이지</a> ·
<a href="https://github.com/hun8902/CoolTarae/releases/download/v1.3.0/CoolTarae-1.3.0-arm64.dmg"><strong>Mac용 DMG 다운로드</strong></a> ·
<a href="https://github.com/hun8902/CoolTarae/releases">릴리즈</a> ·
<a href="https://github.com/hun8902/CoolTarae/issues">문제 제보</a>
</p>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/assets/night.png">
  <img src="docs/assets/journal.png" alt="요일별 작업 시간과 AI 대화를 모아 보는 CoolTarae의 기록 화면">
</picture>

예시 데이터로 촬영한 화면입니다.

## 설치

Apple Silicon Mac과 macOS 26 이상이 필요합니다.

1. [CoolTarae 1.3.0](https://github.com/hun8902/CoolTarae/releases/tag/v1.3.0)에서 DMG를 받습니다.
2. 디스크 이미지를 열고 **CoolTarae.app**을 **Applications** 폴더로 드래그합니다.
3. 디스크 이미지를 추출하고 응용 프로그램 폴더에서 앱을 엽니다.

이 버전에는 임시 서명(ad hoc)이 적용돼 있습니다. Apple Developer ID 서명과 공증은 적용되지 않아 macOS가 실행을 제한할 수 있습니다. 출처를 신뢰하는 경우에만 실행하세요. 직접 빌드하는 방법은 아래에 있습니다.

릴리즈에 첨부된 DMG와 같은 이름의 `.sha256` 파일을 한 폴더에 받은 뒤 해당 폴더에서 다음 명령으로 다운로드한 파일을 대조할 수 있습니다.

```sh
shasum -a 256 -c CoolTarae-1.3.0-arm64.dmg.sha256
```

## 어제 하던 작업 찾기

**기록**에서 요일을 고르면 해당 날짜에 작업한 대화를 볼 수 있습니다. 시간 눈금 한 칸이 한 시간입니다. 눈금의 높이는 기록 건수를 나타냅니다. Codex는 요청의 시작과 종료가 관측된 시간대, 다른 앱은 마지막 활동을 기준으로 합니다.

대화를 눌러 최근 메시지 일부와 확인 가능한 변경 파일을 읽을 수 있습니다. 표시 제목을 편집해도 원본 대화는 그대로 유지됩니다.

| 로컬 기록 | 확인할 수 있는 내용 |
| --- | --- |
| Codex | 최근 대화의 제목, 작업 경로, 마지막 요청 상태, 날짜별 메시지 일부와 파일 변경 |
| Claude Code | 데스크톱 세션과 일치하는 로컬 로그의 최근 메시지, 수정 파일, 작업 상태 |
| Antigravity | 로컬 요약 DB에 저장된 제목, 작업 경로, 최근 활동과 상태 |

클라우드 계정에 로그인할 필요가 없습니다. 앱별 저장 형식, 보존 범위, 접근 권한에 따라 기록이 누락될 수 있습니다. 일부 상태는 마지막 이벤트와 경과 시간으로 추정합니다. AI가 답변을 마친 뒤에도 빌드 결과와 실제 기기 동작은 별도 확인이 필요합니다.

## 메뉴 막대

창을 닫으면 화면을 표시하던 프로세스가 종료되고 번들에 포함된 **CoolTaraeMenu**만 실행됩니다. 도우미는 약 5초마다 로컬 파일의 변경 여부를 확인하며 필요한 상태를 갱신합니다. 날짜별 집계, 전체 대화 화면, 빌드 파일 검사는 창이 닫힌 동안 실행하지 않습니다.

- 진행 중인 작업 수와 확인 요청을 메뉴 막대에서 봅니다. 아이콘만 표시하도록 설정할 수도 있습니다.
- 작업을 선택하면 CoolTarae에서 해당 대화를 엽니다. 창이 열리면 도우미는 종료됩니다.
- **CoolTarae 종료**를 누르면 메뉴 막대에서도 사라집니다. 로그인 시 자동 실행되는 서비스를 설치하지 않습니다.

## 프로젝트와 정리

| 프로젝트별 대화 | 중복 사본 정리 |
| --- | --- |
| ![프로젝트 화면](docs/assets/projects.png) | ![APK 사본과 보존본 경로](docs/assets/storage.png) |

**프로젝트**에서 ⌘O로 폴더를 추가합니다. 대화 제목과 경로를 기준으로 관련 기록을 찾기 때문에 잘못 연결될 수 있습니다. Git 변경 파일과 최근 커밋, 빌드 경로, 관련 대화 제목을 Markdown 인계 문서로 저장할 수 있습니다.

**스냅샷**은 지원하는 확장자의 2MB 미만 소스 파일을 이 Mac에 저장합니다. 프로젝트별 자동 저장을 켜면 5분 간격으로 확인하며, 저장본이 25개에 이르면 자동 저장을 멈춥니다. 복원은 새 폴더에 이루어집니다. 이미지와 빌드 파일 등은 제외되므로 전체 백업은 따로 보관해 주세요.

**정리**는 APK와 AAB를 찾습니다. 같은 크기의 APK는 내용을 비교하고, 정리 직전에 보존본과 사본의 SHA-256을 다시 확인합니다. 직접 선택하고 확인한 중복 APK 사본만 휴지통으로 옮길 수 있습니다. AAB는 정리에서 제외합니다. Android SDK의 aapt와 adb가 있고 승인된 기기 한 대를 연결했다면 기기 설치 버전도 확인할 수 있습니다.

## 단축키

| 키 | 동작 |
| --- | --- |
| ⌘1 · ⌘2 · ⌘3 | 기록 · 프로젝트 · 정리 |
| ← · → | 날짜, 프로젝트, 정리 탭 이동 |
| ⌘T | 오늘로 이동 |
| ⌘O · ⌘F · ⌘R | 폴더 추가 · 검색 · 새로고침 |
| ⌘, | 설정 열기 |
| ⌘W · ⌘Q | 창 닫기 · 앱 종료 |

하단 메뉴는 누른 채 끌어서 전환할 수 있습니다. 손쉬운 사용의 동작 줄이기와 투명도 줄이기 설정을 따릅니다.

## 로컬 데이터와 개인정보

- 앱은 대화와 소스 파일을 외부 서버로 전송하지 않습니다. 사용자가 다른 앱을 열거나 내보낸 문서를 공유할 때는 해당 앱과 공유 대상의 정책이 적용됩니다.
- Codex의 로컬 SQLite DB와 로그, Claude Code 데스크톱 세션과 프로젝트 로그, Antigravity의 대화 요약 DB를 읽습니다. 원본 대화는 수정하지 않습니다.
- 기본 프로젝트는 홈 폴더 아래 Developer, Projects, macapp, android, Sites의 하위 폴더에서 개발 파일을 기준으로 찾습니다. 빌드 파일 검사는 등록 폴더와 문서의 Codex 폴더, 홈의 android 폴더를 대상으로 합니다.
- 호환성을 위해 이전 Tarae의 설정 식별자와 `~/Library/Application Support/Tarae/Versions` 저장 위치를 유지합니다. 소스에 직접 입력된 비밀값은 스냅샷에 남을 수 있습니다.
- 하단 메뉴의 굴절 효과는 CoolTarae 창 안의 일부만 메모리에 그립니다. 다른 앱을 캡처하지 않습니다.
- 이슈를 올릴 때는 스크린샷과 로그에 포함된 실제 대화, 이름, 경로, 인증 정보를 지워 주세요.

## 소스에서 빌드

Swift, AppKit, SwiftUI, SQLite, CryptoKit과 C를 사용합니다. 별도 패키지나 API 키가 필요하지 않습니다. Apple Silicon에서 Swift 6.4와 macOS 27 SDK로 빌드를 확인했습니다.

```sh
git clone https://github.com/hun8902/CoolTarae.git
cd CoolTarae
./build.sh
open dist/CoolTarae.app
```

`./test.sh`는 임시 파일로 중복 판정, 보호 대상, 스냅샷 복원과 화면 탐색을 검사합니다. 로컬 AI 기록이 있으면 날짜별 조회도 검사하며, `--scan` 옵션을 붙이면 실제 프로젝트의 빌드 파일을 읽습니다. 테스트는 원본 파일을 휴지통으로 옮기지 않습니다.

빌드 후 `./scripts/dmg.sh`를 실행하면 `dist/`에 DMG와 SHA-256 파일이 생성됩니다. 홈페이지는 `docs/` 아래의 정적 파일로 구성됩니다.
