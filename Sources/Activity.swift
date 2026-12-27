import AppKit
import Foundation
import SQLite3

let fm = FileManager.default
let home = fm.homeDirectoryForCurrentUser
func file(_ s: String) -> URL { home.appendingPathComponent(s) }
func exists(_ u: URL) -> Bool { fm.fileExists(atPath: u.path) }
func contents(_ u: URL) -> [URL] {
  (try? fm.contentsOfDirectory(at: u, includingPropertiesForKeys: nil, options: .skipsHiddenFiles))
    ?? []
}
func changed(_ u: URL) -> Date {
  (try? u.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
    ?? .distantPast
}
func local(_ path: String) -> String {
  (path as NSString).abbreviatingWithTildeInPath.precomposedStringWithCanonicalMapping
}
func bytes(_ n: Int64) -> String { ByteCountFormatter.string(fromByteCount: n, countStyle: .file) }
func stamp(_ d: Date, _ format: String = "M월 d일 HH:mm") -> String {
  let store = Thread.current.threadDictionary
  let key = "CoolTarae.stamp." + format
  let f: DateFormatter
  if let existing = store[key] as? DateFormatter {
    f = existing
  } else {
    f = DateFormatter()
    f.locale = Locale(identifier: "ko_KR")
    f.timeZone = .autoupdatingCurrent
    f.dateFormat = format
    store[key] = f
  }
  return f.string(from: d)
}
func ago(_ t: Date) -> String {
  let sec = max(0, Int(-t.timeIntervalSinceNow))
  if sec < 60 { return "방금" }
  if sec < 3600 { return "\(sec/60)분 전" }
  if sec < 86400 { return "\(sec/3600)시간 전" }
  if sec < 604800 { return "\(sec/86400)일 전" }
  return stamp(t, "M월 d일")
}
func duration(_ t: Date) -> String {
  let s = max(0, Int(-t.timeIntervalSinceNow))
  return s >= 3600
    ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60)
    : String(format: "%02d:%02d", s / 60, s % 60)
}
func json(_ d: Data) -> [String: Any]? {
  (try? JSONSerialization.jsonObject(with: d)) as? [String: Any]
}
func tail(_ url: URL, limit: Int = 131072) -> [Data] {
  guard let f = try? FileHandle(forReadingFrom: url) else { return [] }
  defer { try? f.close() }
  if let n = try? f.seekToEnd(), n > limit {
    try? f.seek(toOffset: n - UInt64(limit))
  } else {
    try? f.seek(toOffset: 0)
  }
  guard let data = try? f.read(upToCount: limit) else { return [] }
  // Read in reverse order without copying a fresh Data buffer for each log line.
  return data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) -> [Data] in
    var lines = [Data]()
    var end = raw.count
    var i = raw.count
    while i > 0 {
      i -= 1
      if raw[i] == 10 {
        if i + 1 < end { lines.append(data[(i + 1)..<end]) }
        end = i
      }
    }
    if end > 0 { lines.append(data[..<end]) }
    return lines
  }
}

final class DB {
  private var db: OpaquePointer?
  init?(_ url: URL) {
    guard exists(url) else { return nil }
    var handle: OpaquePointer?
    let noLog = !exists(URL(fileURLWithPath: url.path + "-wal"))
    let name = noLog ? url.absoluteString + "?immutable=1" : url.path
    guard sqlite3_open_v2(name, &handle, SQLITE_OPEN_READONLY | SQLITE_OPEN_URI, nil) == SQLITE_OK
    else {
      sqlite3_close(handle)
      return nil
    }
    db = handle
    sqlite3_busy_timeout(db, 120)
    sqlite3_exec(db, "PRAGMA cache_size=-384", nil, nil, nil)
  }
  deinit { sqlite3_close(db) }
  func rows(_ sql: String, _ key: String? = nil) -> [[String]] {
    var out = [[String]]()
    each(sql, key) { out.append($0) }
    return out
  }
  func each(_ sql: String, _ key: String? = nil, _ block: ([String]) -> Void) {
    var st: OpaquePointer?
    defer { sqlite3_finalize(st) }
    guard sqlite3_prepare_v2(db, sql, -1, &st, nil) == SQLITE_OK else { return }
    if let key {
      sqlite3_bind_text(st, 1, key, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
    }
    while sqlite3_step(st) == SQLITE_ROW {
      block(
        (0..<sqlite3_column_count(st)).map {
          sqlite3_column_text(st, $0).map { String(cString: $0) } ?? ""
        })
    }
  }
}

enum Agent: String, CaseIterable, Identifiable {
  case codex = "Codex"
  case claude = "Claude"
  case gemini = "Antigravity"
  var id: String { rawValue }
  var bundle: String {
    switch self {
    case .codex: return "com.openai.codex"
    case .claude: return "com.anthropic.claudefordesktop"
    case .gemini: return "com.google.antigravity"
    }
  }
  var app: URL? { NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle) }
}
enum Phase: String {
  case busy = "작업 중"
  case done = "응답 완료"
  case stopped = "중단됨"
  case failed = "오류"
  case idle = "대기 중"
  case updated = "기록됨"
  case ask = "확인 필요"
  var live: Bool { self == .busy || self == .ask }
  var finished: Bool { self == .done || self == .failed || self == .stopped || self == .idle }
}
struct Session: Identifiable, Equatable {
  let id: String, agent: Agent, title: String, path: String, date: Date, start: Date, phase: Phase
  var info: String = ""
  var matchText: String {
    (title + " " + path + " " + info).lowercased().precomposedStringWithCanonicalMapping
  }
}
struct Limit: Equatable { let percent: Int, reset: Date, minutes: Int }
struct Feed: Equatable {
  var sessions = [Session]()
  var limit: Limit?
  var live: [Session] { sessions.filter { $0.phase.live } }
  var recent: [Session] {
    sessions.filter {
      $0.date >= Calendar.current.date(
        byAdding: .day, value: -6, to: Calendar.current.startOfDay(for: .now))!
    }
  }
  static func read() -> Feed {
    var f = Feed()
    f.codex()
    f.claude()
    f.gemini()
    f.sessions.sort { $0.date > $1.date }
    return f
  }
  mutating func codex(compact: Bool = false) {
    guard let db = DB(file(".codex/state_5.sqlite")) else { return }
    let h = DB(file(".codex/thread_history_1.sqlite"))
    let q =
      "SELECT id,substr(coalesce(nullif(name,''),title),1,115),cwd,updated_at,rollout_path FROM threads WHERE archived=0 AND source NOT LIKE '%subagent%' ORDER BY updated_at DESC LIMIT 180"
    for (i, r) in db.rows(q).enumerated() {
      let row = h?.rows(
        "SELECT status,started_at,completed_at FROM thread_turns WHERE thread_id=? ORDER BY rollout_ordinal DESC LIMIT 1",
        r[0]
      ).first
      let date = Date(timeIntervalSince1970: Double(r[3]) ?? 0)
      let start = Date(timeIntervalSince1970: Double(row?[1] ?? "") ?? date.timeIntervalSince1970)
      let phase: Phase
      let log = URL(fileURLWithPath: r[4])
      switch row?.first {
      case "completed": phase = .done
      case "inProgress":
        phase = max(changed(log), start).timeIntervalSinceNow > -1800 ? .busy : .updated
      case "failed": phase = .failed
      case "interrupted": phase = .stopped
      default: phase = .updated
      }
      let name = r[1].replacingOccurrences(of: "\n", with: " ").trimmingCharacters(
        in: .whitespacesAndNewlines)
      sessions.append(
        Session(
          id: r[0], agent: .codex, title: name.isEmpty ? "Codex 작업" : name, path: r[2], date: date,
          start: start, phase: phase))
      if !compact && i == 0 {
        for line in tail(log)
        where line.count < 25000 && line.range(of: Data("\"token_count\"".utf8)) != nil {
          if let payload = json(line)?["payload"] as? [String: Any],
            let rates = payload["rate_limits"] as? [String: Any],
            let p = rates["primary"] as? [String: Any], let pct = p["used_percent"] as? Double,
            let reset = p["resets_at"] as? Double, reset > Date().timeIntervalSince1970
          {
            limit = Limit(
              percent: Int(pct), reset: Date(timeIntervalSince1970: reset),
              minutes: p["window_minutes"] as? Int ?? 0)
            break
          }
        }
      }
    }
  }
  mutating func claude(watch: (URL) -> Void = { _ in }) {
    let base = file("Library/Application Support/Claude/claude-code-sessions")
    var logs = [String: URL]()
    let projects = file(".claude/projects")
    watch(projects)
    for d in contents(projects) {
      watch(d)
      for l in contents(d) where l.pathExtension == "jsonl" {
        logs[l.deletingPathExtension().lastPathComponent] = l
      }
    }
    func list(_ dir: URL) -> [URL] {
      watch(dir)
      return contents(dir)
    }
    let metas = list(base).flatMap(list).flatMap(list).filter {
      $0.lastPathComponent.hasPrefix("local_") && $0.pathExtension == "json"
    }
    let iso = ISO8601DateFormatter()
    iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    for u in metas {
      watch(u)
      guard let d = try? Data(contentsOf: u), let obj = json(d), obj["isArchived"] as? Bool != true,
        let id = obj["cliSessionId"] as? String, let title = obj["title"] as? String
      else { continue }
      func time(_ key: String) -> Date {
        Date(timeIntervalSince1970: ((obj[key] as? NSNumber)?.doubleValue ?? 0) / 1000)
      }
      let date = time("lastActivityAt")
      let start = time("latestUserFrameAt")
      var phase: Phase = .updated
      var last = date
      if let log = logs[id] {
        watch(log)
        for line in tail(log, limit: 65536) where line.count < 65536 {
          guard let x = json(line), let key = x["type"] as? String,
            let when = x["timestamp"] as? String, let dt = iso.date(from: when),
            ["user", "assistant"].contains(key)
          else { continue }
          last = max(last, dt)
          if let m = x["message"] as? [String: Any], m["stop_reason"] as? String == "end_turn" {
            phase = .done
          } else if dt.timeIntervalSinceNow > -180 {
            phase = .busy
          }
          break
        }
      }
      if start > time("lastTurnEdgeAt") && start.timeIntervalSinceNow > -180 { phase = .busy }
      if obj["interruptedAwaitingPerson"] as? Bool == true { phase = .ask }
      sessions.append(
        Session(
          id: id, agent: .claude, title: title, path: obj["cwd"] as? String ?? "", date: last,
          start: start.timeIntervalSince1970 > 0 ? start : last, phase: phase,
          info: "\(obj["completedTurns"] as? Int ?? 0)회 응답"))
    }
  }
  mutating func gemini() {
    let db = DB(file(".gemini/antigravity/conversation_summaries.db"))
    let q =
      "SELECT conversation_id,substr(title,1,115),workspace_uris,strftime('%s',last_modified_time),status,killed,not_fully_idle,strftime('%s',last_user_input_time) FROM conversation_summaries WHERE parent_conversation_id='' ORDER BY last_modified_time DESC LIMIT 120"
    for r in db?.rows(q) ?? [] {
      let time = Date(timeIntervalSince1970: Double(r[3]) ?? 0)
      let path =
        ((try? JSONDecoder().decode([String].self, from: Data(r[2].utf8)))?.first).flatMap {
          URL(string: $0)?.path
        } ?? ""
      let phase: Phase =
        r[5] == "1"
        ? .stopped
        : (r[4].hasSuffix("_IDLE") && r[6] == "0"
          ? .idle : (time.timeIntervalSinceNow > -300 ? .busy : .updated))
      sessions.append(
        Session(
          id: r[0], agent: .gemini, title: r[1], path: path, date: time,
          start: Date(timeIntervalSince1970: Double(r[7]) ?? time.timeIntervalSince1970),
          phase: phase))
    }
  }
}

struct SystemStats {
  var cpu = 0.0, ram = 0.0
  private var prev: [UInt32] = []
  mutating func read() {
    var data = host_cpu_load_info()
    var n = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / 4)
    let result = withUnsafeMutablePointer(to: &data) { p in
      p.withMemoryRebound(to: integer_t.self, capacity: Int(n)) {
        host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &n)
      }
    }
    if result == KERN_SUCCESS {
      let t = data.cpu_ticks
      let now = [t.0, t.1, t.2, t.3]
      if !prev.isEmpty {
        let dif = zip(now, prev).map { Double($0 &- $1) }
        cpu = 1 - dif[2] / max(1, dif.reduce(0, +))
      }
      prev = now
    }
    var v = vm_statistics64()
    var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / 4)
    let res = withUnsafeMutablePointer(to: &v) { p in
      p.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
        host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
      }
    }
    if res == KERN_SUCCESS {
      ram = min(
        1,
        Double(v.active_count + v.wire_count + v.compressor_page_count)
          * Double(vm_kernel_page_size) / Double(ProcessInfo.processInfo.physicalMemory))
    }
  }
}
