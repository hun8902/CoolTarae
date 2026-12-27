import Foundation

struct Trail {
  struct Entry: Identifiable {
    var stamp: Date, role: String, value: String
    let id = UUID()
  }
  var notes = [Entry](), files = [String]()
  static func read(_ s: Session, on day: Date? = nil) -> Trail {
    var t = Trail()
    if s.agent == .codex, let db = DB(file(".codex/thread_history_1.sqlite")) {
      let range =
        day.map { d in
          " AND created_at_ms >= \(Int64(midnight(d).timeIntervalSince1970*1000)) AND created_at_ms < \(Int64(offsetDay(midnight(d),1).timeIntervalSince1970*1000)) "
        } ?? ""
      let sql = """
        SELECT item_type,created_at_ms,CASE WHEN item_type='userMessage' THEN substr(json_extract(item_json,'$.content[0].text'),1,400)
        WHEN item_type='agentMessage' THEN substr(json_extract(item_json,'$.text'),1,800) ELSE '' END
        FROM thread_items WHERE thread_id=? \(range) AND item_type IN ('agentMessage','userMessage') ORDER BY rollout_ordinal DESC LIMIT 24
        """
      for r in db.rows(sql, s.id) {
        let txt = r[2].trimmingCharacters(in: .whitespacesAndNewlines)
        guard !txt.isEmpty && !txt.hasPrefix("<") else { continue }
        t.notes.append(
          Entry(
            stamp: Date(timeIntervalSince1970: (Double(r[1]) ?? 0) / 1000),
            role: r[0] == "userMessage" ? "나" : s.agent.rawValue, value: txt))
      }
      let edits = """
        SELECT DISTINCT json_extract(c.value,'$.path') FROM thread_items AS i, json_each(i.item_json,'$.changes') c
        WHERE i.thread_id=? \(range) AND i.item_type='fileChange' AND json_extract(i.item_json,'$.status')='completed' LIMIT 100
        """
      t.files = db.rows(edits, s.id).compactMap(\.first).filter { !$0.isEmpty }
    } else if s.agent == .claude {
      let logs = contents(file(".claude/projects")).map {
        $0.appendingPathComponent(s.id + ".jsonl")
      }
      if let log = logs.first(where: exists) {
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        for line in tail(log, limit: 1_500_000) where line.count < 300_000 {
          guard let o = json(line), let msg = o["message"] as? [String: Any],
            let role = msg["role"] as? String, ["assistant", "user"].contains(role)
          else { continue }
          let dt = iso.date(from: o["timestamp"] as? String ?? "") ?? s.date
          let chunks = msg["content"] as? [[String: Any]] ?? []
          for c in chunks where ["Edit", "Write", "MultiEdit"].contains(c["name"] as? String ?? "")
          {
            if let p = (c["input"] as? [String: Any])?["file_path"] as? String, !t.files.contains(p)
            {
              t.files.append(p)
            }
          }
          let text =
            (msg["content"] as? String)
            ?? (chunks.first { ($0["type"] as? String) == "text" }?["text"] as? String ?? "")
          if !text.isEmpty && !text.hasPrefix("<") && t.notes.count < 16 {
            t.notes.append(
              Entry(
                stamp: dt, role: role == "user" ? "나" : "Claude", value: String(text.prefix(800))))
          }
        }
      }
    }
    return t
  }
}
