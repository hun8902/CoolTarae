import Foundation

@main struct Navigation {
  static func main() throws {
    let m = Model()
    let today = midnight(.now)
    precondition(m.page == .sessions && m.day == today)
    for _ in 0..<10 { m.move(-1) }
    precondition(m.day == offsetDay(today, -10) && m.day == offsetDay(m.rightEdge, -6))
    m.jump(offsetDay(today, 2))
    precondition(m.day == today && m.rightEdge == today)
    m.feed = Feed.read()
    m.reloadProjects()
    m.go(.projects)
    if m.projects.count > 1 {
      precondition(m.detail == m.projects.first)
      m.move(1)
      precondition(m.detail == m.projects[1])
    }
    m.go(.disk)
    m.selected = ["test"]
    m.move(1)
    precondition(m.storageTab == 1 && m.selected.isEmpty)
    m.move(1)
    precondition(m.storageTab == 2)
    m.go(.sessions)
    precondition(!m.searching && m.query.isEmpty)
    if let s = m.feed.sessions.first {
      m.present(s, on: today)
      precondition(m.previewing && m.inspector?.id == s.id)
      m.go(.projects)
      precondition(!m.previewing)
    }
    let a = Project(name: "Alpha", root: file("a"))
    let b = Project(name: "Beta", root: file("b"))
    let event = Session(
      id: "one", agent: .codex, title: "alpha", path: "", date: today, start: today, phase: .busy)
    let updated = Session(
      id: "one", agent: .codex, title: "Beta", path: "", date: today, start: today, phase: .done)
    m.roots = [a, b]
    m.feed = Feed(sessions: [event])
    precondition(m.projects.first == a && m.project(for: event) == a && m.related(b).isEmpty)
    m.feed = Feed(sessions: [updated])
    precondition(m.related(a).isEmpty && m.projects.first == b && m.project(for: updated) == b)
    m.roots = [a]
    precondition(m.project(for: updated) == nil && m.projects == [a])
    print("PASS cache invalidation on conversation edit and project removal")
    let launch = Model()
    launch.start(poll: false)
    precondition(!launch.scanning && !launch.checking)
    print("PASS startup without artifact scan or content comparison")
    print("PASS week boundaries, today clamp, projects, storage selection reset, inspector")
  }
}
