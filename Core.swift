// Run It Back for Mac: fetching the game in pieces and putting it together. The same lists and pieces as the Windows launcher.
import Foundation
import CryptoKit
import Compression

struct Oops: Error, CustomStringConvertible { let description: String; init(_ s: String) { description = s } }
struct Chunk { var id: String; var pack: Int; var at: Int; var stored: Int; var raw: Int }
struct Item { var path: String; var size: Int; var sha: String; var chunks: [Int] }

func hex<S: Sequence>(_ b: S) -> String where S.Element == UInt8 { b.map { String(format: "%02x", $0) }.joined() }
func sha(_ d: Data) -> String { hex(SHA256.hash(data: d)) }

enum Safe {
    static func name(_ s: String) -> Bool { !s.isEmpty && s.count <= 120 && s.first != "." && s.unicodeScalars.allSatisfy { ($0.value >= 48 && $0.value <= 57) || ($0.value >= 65 && $0.value <= 90) || ($0.value >= 97 && $0.value <= 122) || $0 == "." || $0 == "-" || $0 == "_" } }
    static func path(_ s: String) -> Bool { if s.isEmpty || s.count > 300 || s.hasPrefix("/") || s.contains("\\") || s.contains("\0") { return false }; return s.split(separator: "/", omittingEmptySubsequences: false).allSatisfy { $0 != "" && $0 != "." && $0 != ".." } }
}

/// Reads what .NET's BinaryWriter wrote.
struct Reader {
    let d: [UInt8]; var i = 0
    init(_ d: [UInt8]) { self.d = d }
    mutating func need(_ n: Int) throws { if n < 0 || i + n > d.count { throw Oops("list cut short") } }
    mutating func bytes(_ n: Int) throws -> ArraySlice<UInt8> { try need(n); defer { i += n }; return d[i..<i + n] }
    mutating func i32() throws -> Int { let b = Array(try bytes(4)); return Int(Int32(bitPattern: UInt32(b[0]) | UInt32(b[1]) << 8 | UInt32(b[2]) << 16 | UInt32(b[3]) << 24)) }
    mutating func i64() throws -> Int { let b = Array(try bytes(8)); var v: UInt64 = 0; for k in 0..<8 { v |= UInt64(b[k]) << UInt64(8 * k) }; return Int(Int64(bitPattern: v)) }
    mutating func text() throws -> String { var n = 0, s = 0; while true { let b = Int(try bytes(1).first!); n |= (b & 127) << s; if b < 128 { break }; s += 7; if s > 28 { throw Oops("bad text") } }; guard let t = String(bytes: try bytes(n), encoding: .utf8) else { throw Oops("bad text") }; return t }
    mutating func count(_ most: Int) throws -> Int { let n = try i32(); if n < 0 || n > most { throw Oops("list too long") }; return n }
}

final class Manifest {
    var build = "", version = "", packs: [String] = [], chunks: [Chunk] = [], files: [Item] = []
    init(_ data: Data) throws {
        guard data.count > 5, data.prefix(5) == Data("RIBM1".utf8) else { throw Oops("not a game list") }
        let raw = try (Data(data.dropFirst(5)) as NSData).decompressed(using: .zlib) as Data; var r = Reader([UInt8](raw)); build = try r.text(); version = try r.text()
        for _ in 0..<(try r.count(1000)) { let p = try r.text(); if !Safe.name(p) { throw Oops("bad pack name") }; packs.append(p) }
        let n = try r.count(2_000_000); chunks.reserveCapacity(n)
        for _ in 0..<n { let c = Chunk(id: hex(try r.bytes(16)), pack: try r.i32(), at: try r.i64(), stored: try r.i32(), raw: try r.i32()); if c.pack < 0 || c.pack >= packs.count || c.at < 0 || c.raw <= 0 || c.raw > 262144 || c.stored <= 0 || c.stored > c.raw { throw Oops("bad piece") }; chunks.append(c) }
        var seen = Set<String>()
        for _ in 0..<(try r.count(20000)) {
            let p = try r.text(), size = try r.i64(), h = hex(try r.bytes(32)); if !Safe.path(p) || !seen.insert(p.lowercased()).inserted { throw Oops("bad file name") }
            var l: [Int] = [], sum = 0; for _ in 0..<(try r.count(2_000_000)) { let q = try r.i32(); if q < 0 || q >= chunks.count { throw Oops("bad piece number") }; l.append(q); sum += chunks[q].raw }; if sum != size { throw Oops("sizes do not add up") }; files.append(Item(path: p, size: size, sha: h, chunks: l))
        }
    }
}

struct Latest {
    var format = 0, build = "", version = "", manifest = "", sha256 = "", launcher = "", launcherSha = "", launcherBytes = 0, launcherVersion = 0, notes: [String] = []
    init(_ s: String) {
        for line in s.replacingOccurrences(of: "\r", with: "").split(separator: "\n") { guard let e = line.firstIndex(of: "=") else { continue }; let k = line[..<e], v = String(line[line.index(after: e)...].prefix(300)); switch k { case "format": format = Int(v) ?? 0; case "build": build = v; case "version": version = v; case "manifest": manifest = v; case "sha256": sha256 = v.lowercased(); case "launcher": launcher = v; case "launcherSha": launcherSha = v.lowercased(); case "launcherBytes": launcherBytes = Int(v) ?? 0; case "launcherVersion": launcherVersion = Int(v) ?? 0; case "note": if notes.count < 40 { notes.append(v) }; default: break } }
    }
}

/// Talks to one place only, and follows GitHub to its own file servers and nowhere else.
final class Shop: NSObject, URLSessionTaskDelegate {
    let root: String, local: Bool; var session: URLSession!
    init(_ r: String) throws { root = r.hasSuffix("/") ? r : r + "/"; local = r.hasPrefix("http://127.0.0.1:"); super.init(); if !local && !r.hasPrefix("https://github.com/") { throw Oops("unknown host") }; let c = URLSessionConfiguration.ephemeral; c.httpMaximumConnectionsPerHost = 8; c.timeoutIntervalForRequest = 30; c.timeoutIntervalForResource = 600; c.requestCachePolicy = .reloadIgnoringLocalCacheData; c.httpAdditionalHeaders = ["User-Agent": "RunItBackLauncher/1 (Mac)"]; session = URLSession(configuration: c, delegate: self, delegateQueue: nil) }
    func fine(_ u: URL?) -> Bool { guard let u = u, let h = u.host else { return false }; return local ? h == "127.0.0.1" : u.scheme == "https" && (h == "github.com" || h.hasSuffix(".githubusercontent.com")) }
    func urlSession(_ s: URLSession, task: URLSessionTask, willPerformHTTPRedirection r: HTTPURLResponse, newRequest q: URLRequest, completionHandler done: @escaping (URLRequest?) -> Void) { if !fine(q.url) { done(nil); return }; var n = q; if let g = task.originalRequest?.value(forHTTPHeaderField: "Range") { n.setValue(g, forHTTPHeaderField: "Range") }; done(n) }
    /// Waits for the answer. live: told about the task so its progress can be watched.
    func get(_ name: String, from: Int = 0, to: Int = 0, fresh: Bool = false, live: ((URLSessionDataTask) -> Void)? = nil) throws -> Data {
        guard let u = URL(string: root + name + (fresh ? "?t=\(Int(Date().timeIntervalSince1970 * 1000))" : "")), fine(u) else { throw Oops("bad address") }; var q = URLRequest(url: u); if to > from { q.setValue("bytes=\(from)-\(to - 1)", forHTTPHeaderField: "Range") }
        let wait = DispatchSemaphore(value: 0); var got: Data?, bad: Error?, code = 0; let t = session.dataTask(with: q) { d, r, e in got = d; bad = e; code = (r as? HTTPURLResponse)?.statusCode ?? 0; wait.signal() }; live?(t); t.resume(); wait.wait()
        if let e = bad { throw e }; if code == 404 { throw Oops("404") }; if code != (to > from ? 206 : 200) { throw Oops("answer \(code)") }; guard let d = got else { throw Oops("nothing came") }; if to > from && d.count != to - from { throw Oops("cut short") }; return d
    }
}

enum Stage { case idle, comparing, downloading, installing }

final class Updater {
    static let app = "Run It Back.app"
    let home: URL, game: URL, next: URL, shop: Shop; let lock = NSLock(); var stage = Stage.idle, stop = false; private var fixed = 0, live: [Int: URLSessionDataTask] = [:]; var total = 0, pieces = 0, piecesDone = 0, speed = 0.0; let fm = FileManager.default
    init(home: URL, from: String) throws { self.home = home; game = home.appendingPathComponent("Game"); next = home.appendingPathComponent("Next"); shop = try Shop(from) }
    var listFile: URL { home.appendingPathComponent("installed.list") }; var readyFile: URL { next.appendingPathComponent("ready.list") }; var swapFile: URL { home.appendingPathComponent("swapping") }
    var app: URL { game.appendingPathComponent(Updater.app) }
    var done: Int { lock.lock(); defer { lock.unlock() }; return fixed + live.values.reduce(0) { $0 + Int($1.countOfBytesReceived) } }
    func installed() -> Manifest? { guard let d = try? Data(contentsOf: listFile) else { return nil }; return try? Manifest(d) }
    func size(_ u: URL) -> Int { ((try? fm.attributesOfItem(atPath: u.path))?[.size] as? NSNumber)?.intValue ?? -1 }
    func whole(_ m: Manifest?) -> Bool { guard let m = m else { return false }; return m.files.allSatisfy { size(game.appendingPathComponent($0.path)) == $0.size } }
    func look() throws -> Latest { let l = Latest(String(decoding: try shop.get("latest-mac.txt", fresh: true), as: UTF8.self)); if l.format != 1 || !Safe.name(l.build) || !Safe.name(l.manifest) || l.sha256.count != 64 { throw Oops("odd answer") }; return l }

    static func read(_ f: Int32, _ at: Int, _ n: Int, _ b: UnsafeMutableRawPointer) -> Bool { var g = 0; while g < n { let k = pread(f, b + g, n - g, off_t(at + g)); if k <= 0 { return false }; g += k }; return true }
    static func write(_ f: Int32, _ at: Int, _ n: Int, _ b: UnsafeRawPointer) throws { var g = 0; while g < n { let k = pwrite(f, b + g, n - g, off_t(at + g)); if k <= 0 { throw Oops(errno == ENOSPC ? "NOT ENOUGH ROOM" : "could not write") }; g += k } }
    static func id(_ b: UnsafeRawPointer, _ n: Int) -> String { hex(SHA256.hash(data: UnsafeRawBufferPointer(start: b, count: n)).prefix(16)) }

    func fetch(_ l: Latest, deep d0: Bool) throws -> Manifest? {
        stage = .comparing; lock.lock(); fixed = 0; live = [:]; total = 0; pieces = 0; piecesDone = 0; speed = 0; lock.unlock(); let data = try shop.get(l.manifest); if sha(data) != l.sha256 { throw Oops("list does not match") }; let m = try Manifest(data), old = installed(); let deep = d0 || fm.fileExists(atPath: swapFile.path)
        try fm.createDirectory(at: next, withIntermediateDirectories: true); try? fm.removeItem(at: readyFile); let buf = UnsafeMutableRawPointer.allocate(byteCount: 262144, alignment: 16); defer { buf.deallocate() }
        var had: [String: Item] = [:]; old?.files.forEach { had[$0.path] = $0 }
        func right(_ f: Item, _ u: URL) -> Bool { let h = open(u.path, O_RDONLY); if h < 0 { return false }; defer { close(h) }; var at = 0; for c in f.chunks { if stop { return true }; let q = m.chunks[c]; if !Updater.read(h, at, q.raw, buf) || Updater.id(buf, q.raw) != q.id { return false }; at += q.raw }; return true }
        var make: [Item] = []; for f in m.files { let u = game.appendingPathComponent(f.path); var same = had[f.path]?.sha == f.sha && size(u) == f.size; if same && deep { same = right(f, u) }; if !same { make.append(f) }; if stop { return nil } }
        let want = Set(make.map { next.appendingPathComponent($0.path).standardizedFileURL.path }); if let e = fm.enumerator(at: next, includingPropertiesForKeys: [.isRegularFileKey]) { for case let u as URL in e where (try? u.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true && !want.contains(u.standardizedFileURL.path) { try? fm.removeItem(at: u) } }
        var goes: [Int: [(Int, Int)]] = [:], room = 0; for (k, f) in make.enumerated() { var at = 0; for c in f.chunks { goes[c, default: []].append((k, at)); at += m.chunks[c].raw }; room += f.size - max(0, size(next.appendingPathComponent(f.path))) }
        if let v = try? home.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage, Int(v) < room + (200 << 20), v > 0 { throw Oops("NOT ENOUGH ROOM. NEEDS \((room + (200 << 20) - Int(v)) >> 20) MB MORE") }
        var from: [String: (String, Int)] = [:]; if let o = old { for f in o.files { let p = game.appendingPathComponent(f.path).path; if !fm.fileExists(atPath: p) { continue }; var at = 0; for c in f.chunks { let q = o.chunks[c]; if from[q.id] == nil { from[q.id] = (p, at) }; at += q.raw } } }
        var out: [Int32] = [], reading: [String: Int32] = [:]; defer { out.forEach { close($0) }; reading.values.forEach { close($0) } }
        for f in make { let u = next.appendingPathComponent(f.path); try fm.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true); let h = open(u.path, O_RDWR | O_CREAT, 0o644); if h < 0 { throw Oops("could not write") }; out.append(h); if size(u) != f.size { ftruncate(h, off_t(f.size)) } }
        let order = goes.keys.sorted { let a = goes[$0]![0], b = goes[$1]![0]; return a.0 != b.0 ? a.0 < b.0 : a.1 < b.1 }; pieces = order.count; var need: [Int] = []
        for c in order {
            if stop { return nil }; let q = m.chunks[c], g = goes[c]!; var have = g.allSatisfy { Updater.read(out[$0.0], $0.1, q.raw, buf) && Updater.id(buf, q.raw) == q.id }
            if !have, let s = from[q.id] { if reading[s.0] == nil { reading[s.0] = open(s.0, O_RDONLY) }; if let h = reading[s.0], h >= 0, Updater.read(h, s.1, q.raw, buf), Updater.id(buf, q.raw) == q.id { for w in g { try Updater.write(out[w.0], w.1, q.raw, buf) }; have = true } }
            if have { piecesDone += 1 } else { need.append(c); total += q.stored }
        }
        if !need.isEmpty { try pull(m, need, goes, out) }; if stop { return nil }; out.forEach { fsync($0) }; try data.write(to: readyFile); return m
    }

    final class Run { var pack = 0, from = 0, to = 0, has: [Int] = [], tries = 0 }
    func pull(_ m: Manifest, _ need: [Int], _ goes: [Int: [(Int, Int)]], _ out: [Int32]) throws {
        var runs: [Run] = [], r: Run?; for c in need.sorted(by: { let a = m.chunks[$0], b = m.chunks[$1]; return a.pack != b.pack ? a.pack < b.pack : a.at < b.at }) { let q = m.chunks[c]; if r == nil || r!.pack != q.pack || q.at - r!.to > 32768 || q.at < r!.to || q.at + q.stored - r!.from > 4 << 20 { r = Run(); r!.pack = q.pack; r!.from = q.at; r!.to = q.at; runs.append(r!) }; r!.has.append(c); r!.to = q.at + q.stored }
        runs.reverse(); stage = .downloading; var busy = runs.count, bad: Error?, serial = 0; let group = DispatchGroup()
        for _ in 0..<min(6, runs.count) {
            group.enter(); Thread.detachNewThread { [self] in
                defer { group.leave() }; let b = UnsafeMutableRawPointer.allocate(byteCount: 262144, alignment: 16); defer { b.deallocate() }
                while !stop {
                    lock.lock(); let w = bad == nil ? runs.popLast() : nil, left = busy, over = bad != nil; serial += 1; let me = serial; lock.unlock(); if over || left == 0 { return }; guard let w = w else { usleep(50000); continue }
                    do {
                        let d = try shop.get(m.packs[w.pack], from: w.from, to: w.to) { t in self.lock.lock(); self.live[me] = t; self.lock.unlock() }
                        try d.withUnsafeBytes { (p: UnsafeRawBufferPointer) in
                            for c in w.has { let q = m.chunks[c], s = p.baseAddress! + (q.at - w.from); var u = s; if q.stored != q.raw { let n = compression_decode_buffer(b.assumingMemoryBound(to: UInt8.self), q.raw, s.assumingMemoryBound(to: UInt8.self), q.stored, nil, COMPRESSION_ZLIB); if n != q.raw { throw Oops("a piece came out short") }; u = UnsafeRawPointer(b) }; if Updater.id(u, q.raw) != q.id { throw Oops("a piece arrived damaged") }; for g in goes[c]! { try Updater.write(out[g.0], g.1, q.raw, u) } }
                        }
                        lock.lock(); live[me] = nil; fixed += w.has.reduce(0) { $0 + m.chunks[$1].stored }; piecesDone += w.has.count; busy -= 1; lock.unlock()
                    } catch {
                        lock.lock(); live[me] = nil; w.tries += 1; if w.tries > 7 || "\(error)".hasPrefix("NOT ENOUGH") { bad = error }; lock.unlock(); for _ in 0..<(10 * min(20, 1 << w.tries)) where !stop { usleep(50000) }; lock.lock(); runs.insert(w, at: 0); lock.unlock()
                    }
                }
            }
        }
        var was = 0, last = Date(); while group.wait(timeout: .now() + 0.2) == .timedOut { let t = Date().timeIntervalSince(last); if t > 0.9 { let n = done, v = Double(max(0, n - was)) / t; speed = speed <= 0 ? v : speed * 0.88 + v * 0.12; was = n; last = Date(); if stop { lock.lock(); live.values.forEach { $0.cancel() }; lock.unlock() } } }
        if let e = bad { throw e }; if !stop && busy > 0 { throw Oops("not everything arrived") }
    }

    var waiting: Bool { fm.fileExists(atPath: readyFile.path) }
    /// Swaps the new files in. If it is cut off, the next start finishes it.
    func install() throws -> Manifest? {
        if !waiting { return nil }; stage = .installing; let d = try Data(contentsOf: readyFile), m = try Manifest(d), old = installed(); try fm.createDirectory(at: game, withIntermediateDirectories: true); try Data(m.build.utf8).write(to: swapFile)
        for f in m.files { let a = next.appendingPathComponent(f.path), b = game.appendingPathComponent(f.path); if !fm.fileExists(atPath: a.path) { continue }; try fm.createDirectory(at: b.deletingLastPathComponent(), withIntermediateDirectories: true); if rename(a.path, b.path) != 0 { throw Oops("could not move \(f.path)") } }
        let keep = Set(m.files.map { $0.path }); old?.files.forEach { if !keep.contains($0.path) { try? fm.removeItem(at: game.appendingPathComponent($0.path)) } }
        for f in m.files where f.path.contains(".app/Contents/MacOS/") || f.path.hasSuffix(".dylib") { chmod(game.appendingPathComponent(f.path).path, 0o755) } // Windows cannot mark a file as a program, so it is done here
        try d.write(to: listFile, options: .atomic); try? fm.removeItem(at: readyFile); try? fm.removeItem(at: swapFile); return m
    }
}
