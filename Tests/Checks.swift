import CryptoKit
import Foundation

@main struct Checks {
  static func main() throws {
    let dir = URL(fileURLWithPath: CommandLine.arguments[1]).appendingPathComponent(
      UUID().uuidString)
    let src = dir.appendingPathComponent("Test")
    let out = src.appendingPathComponent("build/outputs/apk/release")
    try fm.createDirectory(at: out, withIntermediateDirectories: true)
    func write(_ url: URL, _ text: String) throws {
      try Data(text.utf8).write(to: url, options: .atomic)
    }
    let main = src.appendingPathComponent("Main.swift")
    try write(main, "one")
    try write(src.appendingPathComponent("private-key.pem"), "skip")
    try write(src.appendingPathComponent("tokens.json"), "skip")
    try fm.createDirectory(
      at: src.appendingPathComponent("releases"), withIntermediateDirectories: true)
    let backup = src.appendingPathComponent("releases/saved.apk")
    let copy = out.appendingPathComponent("sample.apk")
    try write(backup, "abc")
    try write(copy, "abc")
    try write(out.appendingPathComponent("unsigned.aab"), "abc")
    try write(out.appendingPathComponent("different.apk"), "xyz")
    try fm.createSymbolicLink(at: src.appendingPathComponent("link.apk"), withDestinationURL: copy)
    let inv = Library.scan([dir])
    let copies = Library.duplicates(inv.all)
    precondition(
      inv.all.count == 4 && copies.count == 1 && copies.first?.target.url.path == copy.path)
    try copies[0].validate()
    try write(backup, "xyz")
    do {
      try copies[0].validate()
      fatalError("changed keeper")
    } catch {}
    print("PASS matching, protected AAB, distinct content, symlink, keeper re-check")
    let p = Project(name: "test", root: src)
    var indexed = inv
    indexed.prepare([p])
    precondition(indexed.builds(p) == inv.builds(p))
    let bufferFile = dir.appendingPathComponent("multi-block.dat")
    let large = Data(repeating: 0x4f, count: 2 * 1024 * 1024 + 259)
    try large.write(to: bufferFile)
    let streamed = try digest(bufferFile)
    let expected = SHA256.hash(data: large).map { String(format: "%02x", $0) }.joined()
    precondition(streamed == expected)
    print("PASS streaming file comparison and project file index")
    let snap = try Vault.save(p)!
    precondition(snap.files.count == 1)
    let same = try Vault.save(p)
    precondition(same == nil)
    try write(main, "two")
    let newer = try Vault.save(p)
    precondition(newer != nil)
    let fresh = try Vault.export(p, snap, to: dir)
    let old = try String(contentsOf: fresh.appendingPathComponent("Main.swift"), encoding: .utf8)
    let live = try String(contentsOf: main, encoding: .utf8)
    precondition(old == "one" && live == "two")
    print("PASS revisions, exclusions, separate restore, source intact")
    let log = dir.appendingPathComponent("sample.log")
    try write(log, "첫째\n\n둘째\n끝\n")
    precondition(tail(log).map { String(decoding:$0,as:UTF8.self) } == ["끝","둘째","첫째"])
    try write(log, "abc\nxyz")
    precondition(tail(log,limit:5) == [Data("xyz".utf8),Data("c".utf8)])
    print("PASS UTF-8 log tail, ordering and partial lines")
    let feed = Feed.read()
    for a in Agent.allCases {
      let sessions = feed.sessions.filter { $0.agent == a }
      if let s = sessions.first {
        print(a.rawValue, sessions.count, "recent entries", Trail.read(s).notes.count)
      }
    }
    let start = Date()
    let book = DayBook.read(feed.sessions)
    print("Live", feed.live.count, "days", book.days.count, "seconds", -start.timeIntervalSinceNow)
    var n = 0
    for day in book.days.prefix(8) {
      for hit in book.hits(day) where hit.session.agent == .codex {
        let log = Trail.read(hit.session, on: day)
        precondition(log.notes.allSatisfy { midnight($0.stamp) == day })
        n += log.notes.count
      }
    }
    print("PASS day filter on", n, "entries")
    if CommandLine.arguments.contains("--scan") {
      let time = Date()
      let scan = Library.scan(
        [Project.codex, file("android")]
          + Project.defaults().map(\.root))
      print(
        "Inventory", scan.all.count, "exclusions", scan.excluded, "bytes", bytes(scan.size), "sec",
        -time.timeIntervalSinceNow)
      let pairs = Library.duplicates(scan.all)
      print(
        "Duplicates", pairs.count, "bytes", bytes(pairs.reduce(0) { $0 + $1.target.size }), "sec",
        -time.timeIntervalSinceNow)
    }
  }
}
