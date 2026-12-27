import AppKit
import SwiftUI

enum Page: String, CaseIterable, Identifiable {
  case sessions = "기록"
  case projects = "프로젝트"
  case disk = "정리"
  case settings = "설정"
  var id: String { rawValue }
  var symbol: String {
    switch self {
    case .sessions: return "waveform"
    case .projects: return "folder.fill"
    case .disk: return "internaldrive.fill"
    case .settings: return "gearshape.fill"
    }
  }
}
enum SearchMode: String, CaseIterable {
  case all = "전체"
  case active = "진행 중"
  case recent = "최근 7일"
}
let prefs = UserDefaults.standard
func reveal(_ url: URL) { NSWorkspace.shared.activateFileViewerSelecting([url]) }
func folder() -> URL? {
  let panel = NSOpenPanel()
  panel.canChooseDirectories = true
  panel.canChooseFiles = false
  panel.allowsMultipleSelection = false
  panel.canCreateDirectories = true
  panel.prompt = "선택"
  return panel.runModal() == .OK ? panel.url : nil
}
func copyText(_ t: String) {
  NSPasteboard.general.clearContents()
  NSPasteboard.general.setString(t, forType: .string)
}
func message(_ title: String, _ desc: String) {
  let a = NSAlert()
  a.messageText = title
  a.informativeText = desc
  a.addButton(withTitle: "확인")
  a.runModal()
}

class Model: ObservableObject {
  @Published var page: Page = .sessions
  @Published var day = midnight(Date())
  @Published var rightEdge = midnight(Date())
  @Published var searching = false
  @Published var storageTab = 0
  @Published var book = DayBook()
  @Published var previewing = false
  @Published var labels = prefs.dictionary(forKey: "labels") as? [String: String] ?? [:]
  func jump(_ d: Date) {
    let target = min(midnight(d), midnight(.now))
    if target > rightEdge { rightEdge = target }
    if target < offsetDay(rightEdge, -6) { rightEdge = min(midnight(.now), offsetDay(target, 6)) }
    day = target
  }
  func move(_ n: Int) {
    if page == .sessions {
      jump(offsetDay(day, n))
    } else if page == .projects, let p = detail, let i = projects.firstIndex(of: p),
      projects.indices.contains(i + n)
    {
      open(projects[i + n])
    } else if page == .disk {
      storageTab = max(0, min(2, storageTab + n))
      selected = []
    }
  }
  func setLabel(_ s: Session, _ label: String) {
    let title = label.trimmingCharacters(in: .whitespacesAndNewlines)
    labels[s.id] = title.isEmpty ? nil : title
    prefs.set(labels, forKey: "labels")
  }
  @Published var query = ""
  @Published var mode: SearchMode = .all
  @Published var agent: Agent?
  @Published var detail: Project?
  @Published var feed = Feed() { didSet { invalidateProjects() } }
  var stats = SystemStats()
  var last: Date?
  @Published var scanning = false
  @Published var checking = false
  @Published var library = Library() { didSet { sortedProjects = nil } }
  @Published var roots = [Project]() {
    didSet {
      matchesBySession = [:]
      invalidateProjects()
    }
  }
  @Published var versions = [String: Version]()
  @Published var selected = Set<String>()
  @Published var moving = false
  @Published var pins = Set(prefs.stringArray(forKey: "protected") ?? [])
  @Published var backups = Set(prefs.stringArray(forKey: "watch") ?? [])
  @Published var history = History()
  @Published var points = [Checkpoint]()
  @Published var saving = false
  @Published var notice = ""
  @Published var device = ""
  @Published var statusDetails = !prefs.bool(forKey: "menuIconOnly") {
    didSet {
      prefs.set(!statusDetails, forKey: "menuIconOnly")
      onStatus?()
    }
  }
  private(set) var recentChange: Session?
  var pendingSession: String?
  var refresh = false
  var scanDate: Date?
  var showWindow: (() -> Void)?, onStatus: (() -> Void)?
  var timers = [Timer](), hide: DispatchWorkItem?, scanAgain = false, initial = false
  let queue = DispatchQueue(label: "CoolTarae.Snapshots", qos: .utility)
  @Published var projectTab = 0
  @Published var inspector: Session?
  @Published var log = Trail()
  @Published var showSettings = false
  @Published var appearance = prefs.integer(forKey: "appearance") {
    didSet {
      prefs.set(appearance, forKey: "appearance")
      NSApp.appearance =
        appearance == 0 ? nil : NSAppearance(named: appearance == 1 ? .aqua : .darkAqua)
    }
  }
  func name(_ s: Session) -> String { labels[s.id] ?? s.title }
  @Published var readingDay: Date?
  var fetchToken = 0
  func inspect(_ s: Session) {
    let on = readingDay
    fetchToken += 1
    let tag = fetchToken
    if inspector?.id != s.id { log = Trail() }
    inspector = s
    DispatchQueue.global(qos: .userInitiated).async {
      let info = Trail.read(s, on: on)
      DispatchQueue.main.async {
        if self.inspector?.id == s.id && self.fetchToken == tag { self.log = info }
      }
    }
  }
  private var sortedProjects: [Project]?
  private var grouped: [Project: [Session]]?
  private var firstProject = [String: Project]()
  private var matchesBySession = [String: (String, String, String, [Project])]()
  private func invalidateProjects() {
    sortedProjects = nil
    grouped = nil
  }
  private func groupIfNeeded() {
    guard grouped == nil else { return }
    var result = [Project: [Session]]()
    var first = [String: Project]()
    var next = [String: (String, String, String, [Project])]()
    let all = roots
    for session in feed.sessions {
      let matches: [Project]
      if let prev = matchesBySession[session.id], prev.0 == session.title,
        prev.1 == session.path, prev.2 == session.info
      {
        matches = prev.3
      } else {
        let text = session.matchText
        matches = all.filter { $0.matches(text) }
      }
      next[session.id] = (session.title, session.path, session.info, matches)
      first[session.id] = matches.first
      for project in matches { result[project, default: []].append(session) }
    }
    matchesBySession = next
    firstProject = first
    grouped = result
  }
  func project(for session: Session) -> Project? {
    groupIfNeeded()
    return firstProject[session.id]
  }
  var projects: [Project] {
    if let cached = sortedProjects { return cached }
    groupIfNeeded()
    let ranked = roots.map { p -> (Project, Date) in
      let recent = grouped?[p]?.first?.date ?? .distantPast
      return (p, max(recent, library.builds(p).first?.date ?? .distantPast))
    }
    let ordered = ranked.sorted { $0.1 == $1.1 ? $0.0.name < $1.0.name : $0.1 > $1.1 }.map { $0.0 }
    sortedProjects = ordered
    return ordered
  }
  func related(_ p: Project) -> [Session] {
    groupIfNeeded()
    return grouped?[p] ?? []
  }
  var collisions: [Project] {
    roots.filter { p in Set(related(p).filter { $0.phase.live }.map(\.agent)).count > 1 }
  }
  private var started = false
  private var inventoryReady = false
  private var checkedCopies = false
  private var wantsCopies = false
  func requireFiles(_ copies: Bool = false) {
    guard started else { return }
    if copies { wantsCopies = true }
    if !inventoryReady {
      if !scanning && !checking && !moving { scan() }
    } else if copies && !checkedCopies && !checking && !scanning {
      checkCopies()
    }
  }
  func start(poll: Bool = true) {
    started = true
    reloadProjects()
    tick()
    if poll {
      startTimers()
      if ProcessInfo.processInfo.environment["COOLTARAE_SHOW"] == nil {
        if let d = prefs.object(forKey: "resumeDay") as? Date,
          prefs.object(forKey: "closedOn") as? Date == midnight(.now)
        {
          jump(d)
        }
        if let name = prefs.string(forKey: "resumePage"), let target = Page(rawValue: name) {
          if target == .projects,
            let project = roots.first(where: { $0.id == prefs.string(forKey: "resumeProject") })
          {
            open(project)
            projectTab = min(3, max(0, prefs.integer(forKey: "resumeProjectTab")))
          } else if target == .disk {
            go(.disk)
            storageTab = min(2, max(0, prefs.integer(forKey: "resumeStorageTab")))
          }
        }
      }
    }
  }
  func startTimers() {
    timers.forEach { $0.invalidate() }
    timers.removeAll()
    timers.append(
      Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in self?.tick() })
    timers.append(
      Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { [weak self] _ in
        self?.autoSave()
      })
  }
  func reloadProjects() {
    let overrides = prefs.dictionary(forKey: "projects") as? [String: String] ?? [:]
    let hidden = Set(prefs.stringArray(forKey: "hidden") ?? [])
    var all = Project.defaults().filter { overrides[$0.name] == nil && !hidden.contains($0.name) }
    for (name, path) in overrides.sorted(by: { $0.key < $1.key }) {
      let p = Project(name: name, root: URL(fileURLWithPath: path))
      all.removeAll { $0.id == p.id }
      all.append(p)
    }
    roots = all
  }
  func add(_ replace: Project? = nil) {
    guard let url = folder() else { return }
    guard url.pathComponents.count > 3 && url.path != home.path && url.path != Project.codex.path
    else {
      message("프로젝트 폴더를 선택해 주세요.", "범위가 너무 넓습니다.")
      return
    }
    if let found = roots.first(where: { $0.id == url.path }) {
      open(found)
      return
    }
    var map = prefs.dictionary(forKey: "projects") as? [String: String] ?? [:]
    var title = replace?.name ?? url.lastPathComponent
    if replace == nil && roots.contains(where: { $0.name == title }) {
      title += " · " + url.deletingLastPathComponent().lastPathComponent
    }
    if let replace {
      backups.remove(replace.id)
      prefs.set(Array(backups), forKey: "watch")
    }
    map[title] = url.path
    prefs.set(map, forKey: "projects")
    reloadProjects()
    scan()
    if let p = roots.first(where: { $0.name == title }) { open(p) }
  }
  func unlist(_ p: Project) {
    var map = prefs.dictionary(forKey: "projects") as? [String: String] ?? [:]
    map[p.name] = nil
    prefs.set(map, forKey: "projects")
    var hidden = Set(prefs.stringArray(forKey: "hidden") ?? [])
    hidden.insert(p.name)
    prefs.set(Array(hidden), forKey: "hidden")
    backups.remove(p.id)
    prefs.set(Array(backups), forKey: "watch")
    detail = nil
    reloadProjects()
    go(.projects)
    scan()
  }
  private var historyRevision = [Date]()
  func tick(force: Bool = false) {
    if refresh { return }
    refresh = true
    let previous = feed.sessions
    let lastRevision = historyRevision
    DispatchQueue.global(qos: .userInitiated).async {
      let revision = ["", "-wal", "-journal"].map {
        changed(file(".codex/thread_history_1.sqlite" + $0))
      }
      let new = autoreleasepool { Feed.read() }
      let nextBook =
        (force || revision != lastRevision || previous != new.sessions)
        ? autoreleasepool { DayBook.read(new.sessions) } : nil
      DispatchQueue.main.async {
        self.historyRevision = revision
        let old = self.feed
        if let prev = self.last, midnight(prev) != midnight(.now), self.day == midnight(prev) {
          self.jump(.now)
        }
        self.stats.read()
        if self.feed != new || !self.initial {
          self.feed = new
        }
        if let nextBook,
          self.book.byDay != nextBook.byDay || self.book.sessions != nextBook.sessions
        {
          self.book = nextBook
        }
        self.last = Date()
        self.refresh = false
        let done = new.sessions.first { s in s.phase.finished && old.live.contains { $0.id == s.id }
        }
        if let done {
          self.recentChange = done
          self.hide?.cancel()
          let job = DispatchWorkItem { [weak self = self] in
            self?.recentChange = nil
            self?.onStatus?()
          }
          self.hide = job
          DispatchQueue.main.asyncAfter(deadline: .now() + 8, execute: job)
        }
        if !self.initial, self.page == .projects, self.detail == nil,
          let project = self.projects.first
        {
          self.open(project)
        }
        self.initial = true
        if let pending = self.pendingSession {
          self.pendingSession = nil
          if let s = new.sessions.first(where: { $0.id == pending }) { self.show(s) }
        }
        if self.previewing, let s = self.inspector,
          let current = new.sessions.first(where: { $0.id == s.id }),
          current.date != s.date
        {
          self.inspect(current)
        }
        self.onStatus?()
      }
    }
  }
  func scan() {
    if scanning || checking || moving {
      scanAgain = true
      return
    }
    scanning = true
    inventoryReady = false
    checkedCopies = false
    wantsCopies = page == .disk
    selected = []
    scanAgain = false
    let projects = roots
    let all =
      [Project.codex, file("android")] + projects.map(\.root)
    var paths = [URL]()
    for url in all
    where !paths.contains(where: { url.path == $0.path || url.path.hasPrefix($0.path + "/") }) {
      paths.append(url)
    }
    let locations = paths
    DispatchQueue.global(qos: .utility).async {
      var resultFiles = Library.scan(locations)
      resultFiles.prepare(projects)
      let inventory = resultFiles
      var result = [String: Version]()
      for p in projects {
        if let f = inventory.builds(p).first(where: { $0.apk }), let v = Version.read(f) {
          result[p.id] = v
        }
      }
      let table = result
      DispatchQueue.main.async {
        self.scanning = false
        if self.scanAgain {
          self.scan()
          return
        }
        self.library = inventory
        self.versions = table
        self.inventoryReady = true
        self.scanDate = Date()
        if self.wantsCopies || self.page == .disk { self.checkCopies() }
      }
    }
  }
  private func checkCopies() {
    guard !checking, !moving, !scanning, !checkedCopies else { return }
    checking = true
    let files = library.all
    DispatchQueue.global(qos: .utility).async {
      let matches = Library.duplicates(files)
      let free = Library.freeSpace()
      DispatchQueue.main.async {
        self.library.pairs = matches
        self.library.free = free
        self.checkedCopies = true
        self.checking = false
        if self.scanAgain { self.scan() }
      }
    }
  }
  func go(_ dest: Page, filter: Agent? = nil) {
    if dest == .settings {
      showSettings = true
      return
    }
    previewing = false
    searching = false
    selected.removeAll()
    page = dest
    agent = filter
    mode = .all
    query = ""
    notice = ""
    device = ""
    if dest == .disk { requireFiles(true) }
    if dest == .projects { requireFiles() }
    if dest == .projects && detail == nil, let p = projects.first { open(p) }
  }
  func present(_ s: Session, on date: Date? = nil) {
    log = Trail()
    readingDay = s.agent == .codex ? date : nil
    inspect(s)
    previewing = true
  }
  func show(_ s: Session? = nil) {
    showWindow?()
    if let s {
      if page != .sessions { go(.sessions) }
      present(s)
    }
  }
  func open(_ p: Project) {
    page = .projects
    requireFiles()
    previewing = false
    searching = false
    query = ""
    detail = p
    history = History()
    points = []
    device = ""
    notice = ""
    projectTab = 0
    DispatchQueue.global(qos: .userInitiated).async {
      let list = Vault.list(p)
      DispatchQueue.main.async { if self.detail == p { self.points = list } }
      let h = History.read(p)
      DispatchQueue.main.async { if self.detail == p { self.history = h } }
    }
  }
  func pin(_ a: Artifact) {
    if pins.contains(a.id) {
      pins.remove(a.id)
    } else {
      pins.insert(a.id)
      selected.remove(a.id)
    }
    prefs.set(Array(pins), forKey: "protected")
  }
  var pairs: [CopyPair] { library.pairs.filter { !pins.contains($0.id) } }
  var recoverable: Int64 { pairs.reduce(0) { $0 + $1.target.size } }
  var selectedBytes: Int64 {
    pairs.filter { selected.contains($0.id) }.reduce(0) { $0 + $1.target.size }
  }
  func cleanup() {
    let targets = pairs.filter { selected.contains($0.id) }
    guard !targets.isEmpty && !moving && !checking && !scanning else { return }
    let sheet = NSAlert()
    sheet.messageText = "중복 APK \(targets.count)개를 휴지통으로 옮길까요?"
    sheet.informativeText =
      "선택한 사본의 합계는 \(bytes(selectedBytes))입니다. 원본과 내용이 같은지 다시 확인합니다. 휴지통을 비우기 전에는 Finder에서 복구할 수 있습니다."
    sheet.addButton(withTitle: "취소")
    sheet.addButton(withTitle: "휴지통으로 이동")
    guard sheet.runModal() == .alertSecondButtonReturn else { return }
    moving = true
    DispatchQueue.global(qos: .utility).async {
      var failures = [String]()
      for pair in targets {
        do {
          try pair.validate()
          try fm.trashItem(at: pair.target.url, resultingItemURL: nil)
        } catch { failures.append(pair.target.name + " — " + error.localizedDescription) }
      }
      let errors = failures
      DispatchQueue.main.async {
        self.moving = false
        self.scan()
        message(
          "\(targets.count-errors.count)개를 휴지통으로 옮겼습니다.",
          errors.isEmpty ? "보존본은 원래 위치에 있습니다." : errors.prefix(3).joined(separator: "\n"))
      }
    }
  }
  func checkDevice(_ v: Version) {
    let p = detail
    device = "연결 상태 확인 중…"
    DispatchQueue.global().async {
      let value = v.installed()
      DispatchQueue.main.async { if self.detail == p { self.device = value } }
    }
  }
  func toggleBackup(_ p: Project) {
    if backups.contains(p.id) {
      backups.remove(p.id)
    } else {
      backups.insert(p.id)
      save(p)
    }
    prefs.set(Array(backups), forKey: "watch")
  }
  func autoSave() { for p in roots where backups.contains(p.id) { save(p, automatic: true) } }
  func save(_ p: Project, automatic: Bool = false) {
    if !automatic {
      saving = true
      notice = ""
    }
    queue.async {
      let report: String
      do {
        report =
          try Vault.save(p, automatic: automatic) != nil ? "소스 스냅샷을 저장했습니다." : "새로운 변경이 없습니다."
      } catch { report = error.localizedDescription }
      DispatchQueue.main.async {
        if !automatic { self.saving = false }
        if self.detail == p {
          self.points = Vault.list(p)
          self.notice = report
        }
      }
    }
  }
  func restore(_ p: Project, _ v: Checkpoint) {
    guard let dir = folder() else { return }
    saving = true
    queue.async {
      do {
        let out = try Vault.export(p, v, to: dir)
        DispatchQueue.main.async {
          self.saving = false
          reveal(out)
        }
      } catch {
        DispatchQueue.main.async {
          self.saving = false
          message("복원할 수 없습니다.", error.localizedDescription)
        }
      }
    }
  }
  func handoff(_ p: Project) {
    let log = related(p).prefix(6).map {
      "- \(stamp($0.date)) · \($0.agent.rawValue) · \(name($0)) · \($0.phase.rawValue)"
    }.joined(separator: "\n")
    let changes = history.changes.prefix(50).joined(separator: "\n")
    let lastBuild =
      library.builds(p).first.map { "\(local($0.id)) (\(stamp($0.date)))" } ?? "확인되지 않음"
    let out = """
      # \(p.name) 작업 인계
      작성 일시 \(stamp(Date(),"yyyy-MM-dd HH:mm"))
      소스 폴더 \(p.id)
      최근 빌드 파일 \(lastBuild)
      \(device.isEmpty ? "기기 설치 상태 미확인" : device)
      실사용 검증은 별도 확인 필요

      ## 관련 AI 대화 (제목과 경로로 추정)
      \(log)

      ## Git 변경 파일 (최대 50개)
      \(history.hasGit ? changes : "Git 기록을 읽을 수 없음")

      ## 최근 커밋
      \(history.commits.joined(separator:"\n"))
      """
    let panel = NSSavePanel()
    panel.nameFieldStringValue = p.name + "-인계.md"
    if panel.runModal() == .OK, let url = panel.url {
      do {
        try out.write(to: url, atomically: true, encoding: .utf8)
        reveal(url)
      } catch { message("저장 실패", error.localizedDescription) }
    }
  }
}
