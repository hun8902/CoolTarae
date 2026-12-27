import AppKit
import CryptoKit
import Darwin
import Foundation

func normalized(_ s: String) -> String { s.precomposedStringWithCanonicalMapping.lowercased() }
struct Project: Identifiable, Hashable {
  let name: String, root: URL
  var id: String { root.path.precomposedStringWithCanonicalMapping }
  var key: String { normalized(name) }
  var aliases: [String] {
    let words = name.unicodeScalars.reduce(into: "") { result, scalar in
      if !result.isEmpty && CharacterSet.uppercaseLetters.contains(scalar) { result += " " }
      result.unicodeScalars.append(scalar)
    }
    return Array(Set([key, normalized(words), key.replacingOccurrences(of: "-", with: " ")]))
  }
  func matches(_ text: String) -> Bool {
    aliases.contains { text.contains($0) } || text.contains(normalized(root.path) + "/")
  }
  static var codex: URL {
    let p = file("문서/Codex")
    return exists(p) ? p : file("Documents/Codex")
  }
  static func defaults() -> [Project] {
    var projects = [Project]()
    var seen = Set<String>()
    let markers = [
      ".git", "Package.swift", "build.gradle", "build.gradle.kts", "package.json", "pyproject.toml",
      "Cargo.toml", "Sources",
    ]
    for folder in ["Developer", "Projects", "macapp", "android", "Sites"] {
      for dir in contents(file(folder)).sorted(by: { $0.path < $1.path }) {
        guard (try? dir.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) != true else {
          continue
        }
        let root = [dir, dir.appendingPathComponent("프로젝트")].first { url in
          markers.contains { exists(url.appendingPathComponent($0)) }
        }
        guard let root, seen.insert(root.path).inserted else { continue }
        projects.append(Project(name: dir.lastPathComponent, root: root))
      }
    }
    return projects
  }
  var kind: String {
    if exists(root.appendingPathComponent("package.json")) { return "Web" }
    if exists(root.appendingPathComponent("extension/manifest.json")) { return "확장 프로그램" }
    if exists(root.appendingPathComponent("android"))
      && (exists(root.appendingPathComponent("macos"))
        || exists(root.appendingPathComponent("Sources")))
    {
      return "macOS  ·  Android"
    }
    if exists(root.appendingPathComponent("gradlew"))
      || exists(root.appendingPathComponent("android"))
    {
      return "Android"
    }
    if exists(root.appendingPathComponent("Package.swift"))
      || exists(root.appendingPathComponent("Sources"))
    {
      return "Swift"
    }
    return "프로젝트"
  }
}

struct Artifact: Identifiable, Hashable {
  let url: URL, size: Int64, date: Date, inode: UInt64
  let name: String, id: String, apk: Bool
  var disposable: Bool {
    let path = normalized(url.path)
    return apk
      && (path.contains("/build/outputs/apk/")
        || path.contains("/codex/") && path.contains("/work/"))
      && !["/releases/", "/설치파일/", "/backup/", "/archive/", "/배포/", "/백업/"].contains(
        where: path.contains)
  }
  init?(_ u: URL) {
    guard let a = try? fm.attributesOfItem(atPath: u.path),
      a[.type] as? FileAttributeType == .typeRegular,
      let size = a[.size] as? NSNumber, let ino = a[.systemFileNumber] as? NSNumber,
      let date = a[.modificationDate] as? Date
    else { return nil }
    url = u
    id = u.path
    name = u.lastPathComponent
    apk = u.pathExtension.lowercased() == "apk"
    self.size = size.int64Value
    self.date = date
    inode = ino.uint64Value
  }
}
func digest(_ url: URL) throws -> String {
  let h = try FileHandle(forReadingFrom: url)
  defer { try? h.close() }
  var hash = SHA256()
  // Reuse the same allocation for the whole stream. FileHandle's bridged
  // NSData chunks otherwise survive until the enclosing GCD job drains.
  let fd = h.fileDescriptor
  var buffer = [UInt8](repeating: 0, count: 512 * 1024)
  try buffer.withUnsafeMutableBytes { raw in
    while true {
      let n = Darwin.read(fd, raw.baseAddress, raw.count)
      if n == 0 { break }
      if n < 0 {
        if errno == EINTR { continue }
        throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
      }
      hash.update(bufferPointer: UnsafeRawBufferPointer(rebasing: raw.prefix(n)))
    }
  }
  return hash.finalize().map { String(format: "%02x", $0) }.joined()
}
struct CopyPair: Identifiable {
  var target: Artifact, keeper: Artifact, sum: String
  var id: String { target.id }
  func validate() throws {
    guard target.disposable, target.inode != keeper.inode,
      target.url.resolvingSymlinksInPath().path == target.id,
      keeper.url.resolvingSymlinksInPath().path == keeper.id,
      Artifact(target.url) == target, Artifact(keeper.url) == keeper,
      try digest(target.url) == sum, try digest(keeper.url) == sum,
      Artifact(target.url) == target, Artifact(keeper.url) == keeper
    else { throw Issue("파일이 변경됐거나 보존본을 확인할 수 없습니다.") }
  }
}
struct Issue: LocalizedError {
  var errorDescription: String?
  init(_ msg: String) { errorDescription = msg }
}
struct Library {
  var all = [Artifact](), pairs = [CopyPair](), excluded = 0
  var index = [String: [Artifact]]()
  var size: Int64 { all.reduce(0) { $0 + $1.size } }
  var reclaim: Int64 { pairs.reduce(0) { $0 + $1.target.size } }
  var free: Int64 = Library.freeSpace()
  static func freeSpace() -> Int64 {
    ((try? fm.attributesOfFileSystem(forPath: home.path)[.systemFreeSize]) as? NSNumber)?.int64Value
      ?? 0
  }
  func builds(_ p: Project) -> [Artifact] {
    index[p.id]
      ?? all.filter {
        p.matches(normalized($0.id))
          && !normalized($0.id).contains("/assets/projects/archive-")
      }
  }
  mutating func prepare(_ projects: [Project]) {
    let names = all.map { normalized($0.id) }
    for project in projects {
      let aliases = project.aliases
      let base = normalized(project.root.path) + "/"
      index[project.id] =
        all.indices.compactMap { i in
          let path = names[i]
          return (aliases.contains(where: path.contains) || path.contains(base))
            && !path.contains("/assets/projects/archive-") ? all[i] : nil
        }
    }
  }
  static func scan(_ roots: [URL]) -> Library {
    var lib = Library()
    var seen = Set<UInt64>()
    let ignore = Set([
      "node_modules", "DerivedData", "intermediates", "transforms", "checkouts", "Index.noindex",
      "xcuserdata", "vendor", "Pods", "venv", "__pycache__", "caches", "objects", "kotlin-dsl",
      "tmp", "incremental", "generated",
    ])
    // Ask the system walker for candidate names before opening any files.
    // NUL delimiters preserve spaces and newlines. Never follow links or use a shell.
    for root in roots where exists(root) {
      let process = Process()
      let pipe = Pipe()
      process.executableURL = URL(fileURLWithPath: "/usr/bin/find")
      var args = ["-P", root.path, "(", "-type", "d", "(", "-name", ".*"]
      for skip in ignore.sorted() + [
        "*.app", "*.framework", "*.bundle", "*.photoslibrary", "*.xcodeproj", "*.xcworkspace",
        "*.xcarchive",
      ] {
        args += ["-o", "-name", skip]
      }
      args += [
        ")", "-prune", ")", "-o", "(", "-type", "f", "(", "-iname", "*.apk", "-o", "-iname",
        "*.aab", ")", "-print0", ")",
      ]
      process.arguments = args
      process.standardInput = FileHandle.nullDevice
      process.standardOutput = pipe
      process.standardError = FileHandle.nullDevice
      do { try process.run() } catch {
        lib.excluded += 1
        continue
      }
      let names = pipe.fileHandleForReading.readDataToEndOfFile()
      process.waitUntilExit()
      if process.terminationStatus != 0 { lib.excluded += 1 }
      for part in names.split(separator: 0) {
        guard let path = String(data: part, encoding: .utf8),
          let a = Artifact(URL(fileURLWithPath: path)), seen.insert(a.inode).inserted
        else { continue }
        lib.all.append(a)
      }
    }
    lib.all.sort { $0.date > $1.date }
    return lib
  }
  static func duplicates(_ files: [Artifact]) -> [CopyPair] {
    var pairs = [CopyPair]()
    for (_, group) in Dictionary(grouping: files.filter { $0.apk && $0.size > 0 }, by: \.size)
    where group.count > 1 && group.contains(where: \.disposable) {
      var matches = [String: [Artifact]]()
      for f in group { if let hash = try? digest(f.url) { matches[hash, default: []].append(f) } }
      for (hash, equal) in matches where equal.count > 1 {
        let keep = equal.first { !$0.disposable } ?? equal[0]
        for f in equal where f.disposable && f.inode != keep.inode {
          pairs.append(CopyPair(target: f, keeper: keep, sum: hash))
        }
      }
    }
    return pairs.sorted { $0.target.size > $1.target.size }
  }
}
func run(_ command: String, _ args: [String], cwd: URL? = nil, timeout: Double = 9) -> String? {
  let p = Process()
  let pipe = Pipe()
  p.executableURL = URL(fileURLWithPath: command)
  p.arguments = args
  p.standardOutput = pipe
  p.standardError = FileHandle.nullDevice
  p.currentDirectoryURL = cwd
  p.standardInput = FileHandle.nullDevice
  do { try p.run() } catch { return nil }
  DispatchQueue.global().asyncAfter(deadline: .now() + timeout) { if p.isRunning { p.terminate() } }
  let data = pipe.fileHandleForReading.readDataToEndOfFile()
  p.waitUntilExit()
  return p.terminationStatus == 0 ? String(data: data, encoding: .utf8) : nil
}
struct Version {
  var pkg: String, name: String, code: String
  static func read(_ f: Artifact) -> Version? {
    let tool = contents(file("Library/Android/sdk/build-tools")).sorted {
      $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedDescending
    }.map { $0.appendingPathComponent("aapt") }.first(where: exists)
    guard f.apk, let tool,
      let line = run(tool.path, ["dump", "badging", f.url.path])?.components(separatedBy: "\n")
        .first
    else { return nil }
    func field(_ key: String) -> String {
      String(
        line.components(separatedBy: key + "='").dropFirst().first?.prefix(while: { $0 != "'" })
          ?? "")
    }
    let pkg = field("name")
    guard pkg.range(of: "^[a-zA-Z][a-zA-Z0-9_.]+$", options: .regularExpression) != nil else {
      return nil
    }
    return Version(pkg: pkg, name: field("versionName"), code: field("versionCode"))
  }
  func installed() -> String {
    let adb = file("Library/Android/sdk/platform-tools/adb").path
    guard let s = run(adb, ["devices"]) else { return "Android SDK의 adb를 실행할 수 없습니다." }
    let devices = s.components(separatedBy: "\n").filter { $0.hasSuffix("\tdevice") }
    guard devices.count == 1, let serial = devices[0].components(separatedBy: "\t").first else {
      return "인증된 Android 기기를 한 대만 연결해 주세요."
    }
    guard let dump = run(adb, ["-s", serial, "shell", "dumpsys", "package", pkg]),
      let row = dump.components(separatedBy: "versionName=").dropFirst().first
    else { return "설치 정보를 찾을 수 없습니다." }
    let v = String(row.prefix(while: { !$0.isWhitespace }))
    let c = String(
      dump.components(separatedBy: "versionCode=").dropFirst().first?.prefix(while: { $0.isNumber })
        ?? "")
    return "기기 설치 버전   \(v) (\(c))   ·   " + (v == name && c == code ? "버전 일치" : "버전 다름")
  }
}

struct History {
  var changes = [String](), commits = [String](), hasGit = false
  static func read(_ p: Project) -> History {
    guard exists(p.root.appendingPathComponent(".git")) else { return History() }
    func git(_ args: [String]) -> [String]? {
      run(
        "/usr/bin/git",
        [
          "--no-optional-locks", "-c", "core.fsmonitor=false", "-c", "core.hooksPath=/dev/null",
          "-c", "core.quotepath=false",
        ] + args, cwd: p.root)?.split(separator: "\n").map(String.init)
    }
    let edits = git([
      "status", "--porcelain", "--untracked-files=normal", "--ignore-submodules=all",
    ])
    return History(
      changes: edits ?? [], commits: git(["log", "-6", "--format=%h   %cs   %s"]) ?? [],
      hasGit: edits != nil)
  }
}
struct Checkpoint: Identifiable {
  let folder: URL
  var id: String { folder.lastPathComponent }
  var date: Date { changed(folder) }
  var manifest: URL { folder.appendingPathComponent("index.json") }
  var files: [String: String] {
    (try? JSONDecoder().decode([String: String].self, from: Data(contentsOf: manifest))) ?? [:]
  }
}
enum Vault {
  static let extensions = Set(
    "swift m mm h kt kts java js ts tsx jsx css html scss vue svelte py rb rs go c cpp hpp gradle xml"
      .split(separator: " ").map(String.init))
  static let ignored = Set([
    "build", "Pods", "vendor", "node_modules", "DerivedData", "dist", "out", "archives",
    "generated", "bin", "venv", "__pycache__", "coverage", "third_party", "Vendor",
  ])
  static func base(_ p: Project) -> URL {
    #if FIXTURE
      return p.root.deletingLastPathComponent().appendingPathComponent("Vault")
    #else
      let key = SHA256.hash(data: Data(p.id.utf8)).prefix(12).map { String(format: "%02x", $0) }
        .joined()
      return file("Library/Application Support/Tarae/Versions/" + key)
    #endif
  }
  static func list(_ p: Project) -> [Checkpoint] {
    contents(base(p)).map { Checkpoint(folder: $0) }.filter { exists($0.manifest) }.sorted {
      $0.id > $1.id
    }
  }
  static func save(_ p: Project, automatic: Bool = false) throws -> Checkpoint? {
    let versions = list(p)
    if automatic && versions.count >= 25 { return nil }
    guard
      let en = fm.enumerator(
        at: p.root,
        includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey],
        options: [.skipsHiddenFiles, .skipsPackageDescendants])
    else { throw Issue("소스 폴더에 접근할 수 없습니다.") }
    var map = [String: String]()
    var total = 0
    let vault = base(p)
    let blobs = vault.appendingPathComponent("Files")
    try fm.createDirectory(
      at: blobs, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    for case let u as URL in en {
      if ignored.contains(u.lastPathComponent) {
        en.skipDescendants()
        continue
      }
      let name = u.lastPathComponent.lowercased()
      guard extensions.contains(u.pathExtension.lowercased()),
        ![
          "secret", "password", "credential", "private-key", "google-services", "token.", "apikey",
          "keystore", "config.local",
        ].contains(where: name.contains),
        let a = try? u.resourceValues(forKeys: [
          .isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey,
        ]), a.isRegularFile == true, a.isSymbolicLink != true, (a.fileSize ?? 0) < 2_000_000
      else { continue }
      total += a.fileSize ?? 0
      if total > 125_000_000 || map.count > 12000 { throw Issue("소스가 너무 큽니다. 더 작은 폴더를 선택해 주세요.") }
      let hash = try autoreleasepool { () throws -> String in
        let data = try Data(contentsOf: u)
        let hash = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        let dest = blobs.appendingPathComponent(hash)
        if !exists(dest) { try data.write(to: dest, options: .atomic) }
        return hash
      }
      let rel = u.pathComponents.dropFirst(p.root.pathComponents.count).joined(separator: "/")
      map[rel] = hash
    }
    guard !map.isEmpty else { throw Issue("저장할 소스 파일이 없습니다.") }
    if let first = versions.first, first.files == map { return nil }
    let version = Checkpoint(
      folder: vault.appendingPathComponent("\(Int(Date().timeIntervalSince1970*1000))"))
    try fm.createDirectory(at: version.folder, withIntermediateDirectories: true)
    try JSONEncoder().encode(map).write(to: version.manifest, options: .atomic)
    return version
  }
  static func export(_ p: Project, _ point: Checkpoint, to dir: URL) throws -> URL {
    let out = dir.appendingPathComponent(
      "CoolTarae-" + point.id + "-" + String(UUID().uuidString.prefix(5)))
    let map = point.files
    guard !map.isEmpty else { throw Issue("스냅샷이 비어 있습니다.") }
    try fm.createDirectory(at: out, withIntermediateDirectories: false)
    for (rel, key) in map {
      guard !rel.hasPrefix("/"), !rel.split(separator: "/").contains(".."), key.count == 64,
        key.allSatisfy(\.isHexDigit)
      else { throw Issue("저장 경로가 올바르지 않습니다.") }
      let src = base(p).appendingPathComponent("Files/" + key)
      let dst = out.appendingPathComponent(rel)
      guard try digest(src) == key else { throw Issue("소스 검증에 실패했습니다.") }
      try fm.createDirectory(at: dst.deletingLastPathComponent(), withIntermediateDirectories: true)
      try fm.copyItem(at: src, to: dst)
    }
    return out
  }
}
