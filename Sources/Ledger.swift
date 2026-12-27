import Foundation

let clock = Calendar.current
func midnight(_ date: Date) -> Date { clock.startOfDay(for: date) }
func offsetDay(_ d: Date, _ value: Int) -> Date {
  clock.date(byAdding: .day, value: value, to: d) ?? d
}
struct DayBook {
  struct Hit: Identifiable {
    let session: Session, date: Date
    var id: String { session.id }
  }
  struct Day: Equatable {
    var bins = [Int](repeating: 0, count: 24)
    var last = [String: Date]()
    mutating func note(_ id: String, _ date: Date, _ hour: Int) {
      bins[hour] += 1
      last[id] = max(last[id] ?? .distantPast, date)
    }
  }
  var byDay = [Date: Day]()
  var sessions = [String: Session]()
  var days: [Date] { byDay.keys.sorted(by: >) }
  func hits(_ date: Date) -> [Hit] {
    let records = byDay[midnight(date)]?.last ?? [:]
    return records.compactMap { key, value in sessions[key].map { Hit(session: $0, date: value) } }
      .sorted { $0.date > $1.date }
  }
  mutating func add(_ id: String, _ date: Date) {
    guard date.timeIntervalSince1970 > 0 else { return }
    let components = clock.dateComponents([.year, .month, .day, .hour], from: date)
    let day = midnight(date)
    byDay[day, default: Day()].note(id, date, components.hour ?? 0)
  }
  static func read(_ items: [Session]) -> DayBook {
    var book = DayBook()
    for s in items { book.sessions[s.id] = s }
    if let db = DB(file(".codex/thread_history_1.sqlite")) {
      db.each(
        "SELECT thread_id,started_at,completed_at FROM thread_turns WHERE started_at>0 ORDER BY started_at DESC LIMIT 50000"
      ) { r in
        guard book.sessions[r[0]] != nil, let start = Double(r[1]) else { return }
        let end = Double(r[2]) ?? start
        let a = Date(timeIntervalSince1970: start)
        let b = Date(timeIntervalSince1970: end)
        book.add(r[0], a)
        if clock.component(.hour, from: a) != clock.component(.hour, from: b)
          || midnight(a) != midnight(b)
        {
          book.add(r[0], b)
        } else {
          let when = max(book.byDay[midnight(a)]?.last[r[0]] ?? a, b)
          book.byDay[midnight(a)]?.last[r[0]] = when
        }
      }
    }
    for s in items {
      let day = midnight(s.date)
      if s.agent != .codex || book.byDay[day]?.last[s.id] == nil {
        book.add(s.id, s.date)
      } else if s.phase.live {
        book.byDay[day]?.last[s.id] = s.date
      }
    }
    return book
  }
}
