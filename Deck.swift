// Run It Back for Mac: the pocket recorder. Same machine, same moves as the Windows one.
import AppKit
import QuartzCore

let args = CommandLine.arguments
func arg(_ n: String) -> String? { guard let i = args.firstIndex(of: n), i + 1 < args.count else { return nil }; return args[i + 1] }
let testing = arg("-home") != nil
let home = arg("-home").map { URL(fileURLWithPath: $0) } ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Run It Back")
let myVersion = Int(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0") ?? 0
func log(_ s: String) { let u = home.appendingPathComponent("launcher.log"); let line = Data("\(Date())  \(s)\n".utf8); if let h = try? FileHandle(forWritingTo: u) { h.seekToEndOfFile(); h.write(line); h.closeFile() } else { try? line.write(to: u) } }

/// What goes on behind the glass: looks for updates every minute, fetches them, starts the game.
final class Works {
    let u: Updater; var mood = "check", line = "", under = "", notes: [String] = [], version = ""; var canPlay = false, playing = false, fresh = false, renewed = false; private var poke = true, deep = false, quit = false, hold = false, next = Date.distantPast, misses = 0; var game: NSRunningApplication?
    init(_ u: Updater) { self.u = u }
    func start() { Thread.detachNewThread { self.loop() } }
    func look() { poke = true }; func mend() { deep = true; poke = true }; func end() { quit = true; u.stop = true }
    func say(_ m: String, _ a: String, _ b: String) { mood = m; line = a; under = b }
    var running: Bool { if let g = game, !g.isTerminated { return true }; let p = u.app.standardizedFileURL.path; return NSWorkspace.shared.runningApplications.contains { $0.bundleURL?.standardizedFileURL.path == p } }
    func ready(_ asked: Bool) { if asked || mood != "ready" { say("ready", fresh ? line : "READY", asked && !fresh ? "YOU HAVE THE NEWEST" : under) } }
    func loop() {
        var have: Manifest?; do { if u.waiting && !running { _ = try u.install() }; have = u.installed() } catch { log("\(error)") }; canPlay = u.whole(have); version = have?.version ?? ""
        while !quit { autoreleasepool {
            if hold || playing { if running { usleep(400000); return }; if playing { playing = false; hold = false; fresh = false; poke = true; say("ready", "WELCOME BACK", "") } }
            if !poke && Date() < next { usleep(120000); return }; let asked = poke; poke = false; next = Date().addingTimeInterval(60); let full = deep; deep = false
            do {
                if asked { say("check", "CHECKING", "LOOKING FOR A NEW DISC") }; let l: Latest; do { l = try u.look(); misses = 0 } catch let e as Oops where e.description == "404" { if canPlay { ready(asked) } else { say("empty", "COMING SOON", "THE FIRST MAC DISC ISN'T OUT YET") }; return }
                notes = l.notes; do { try renew(l) } catch { log("renew \(error)") }
                have = u.installed(); if let h = have, u.whole(h), h.build == l.build, !full { canPlay = true; version = h.version; ready(asked); return }
                u.stop = false; say(have == nil ? "first" : full ? "mend" : "update", full ? "MENDING" : have == nil ? "LOADING DISC" : "NEW DISC", "SEEING WHAT CHANGED"); guard try u.fetch(l, deep: full) != nil else { return }
                canPlay = false; say("swap", "SETTING IT UP", "ALMOST THERE"); let first = have == nil; guard let m = try u.install() else { canPlay = u.whole(u.installed()); return }
                canPlay = u.whole(m); version = m.version; fresh = !first && !full; say("ready", full ? "GOOD AS NEW" : first ? "READY" : "UPDATED", full ? "" : first ? "PRESS PLAY" : l.notes.first ?? "")
            } catch {
                log("\(error)"); misses += 1; next = Date().addingTimeInterval(Double(min(60, 5 * misses))); let s = "\(error)"; if s.hasPrefix("NOT ENOUGH") { say("stuck", "DISK FULL", s) } else if canPlay { say("ready", "OFFLINE", "PLAYING YOUR COPY. TRYING AGAIN SOON") } else { say("stuck", "NO SIGNAL", "CHECK THE INTERNET. TRYING AGAIN SOON"); canPlay = u.whole(u.installed()) }
            }
        } }
    }
    func play() -> Bool {
        if !canPlay || playing { return false }; hold = true; u.stop = true; playing = true; say("play", "NOW PLAYING", "THE GROVE"); let c = NSWorkspace.OpenConfiguration(); c.activates = true; if args.contains("-quietplay") { c.arguments = ["-batchmode", "-nographics", "-selftest", "-logFile", home.appendingPathComponent("game.log").path] }
        let sem = DispatchSemaphore(value: 0); var ok = false; DispatchQueue.global().async { NSWorkspace.shared.openApplication(at: self.u.app, configuration: c) { a, e in self.game = a; ok = a != nil; if let e = e { log("play \(e)") }; sem.signal() }; sem.wait(); if !ok { self.playing = false; self.hold = false; self.say("stuck", "WON'T START", "PRESS THE COG TO MEND IT") } }; return true
    }
    /// A newer launcher, never an older one: fetched, checked, and used from the next start.
    func renew(_ l: Latest) throws {
        if renewed || l.launcherVersion <= myVersion || !Safe.name(l.launcher) || l.launcherSha.count != 64 || l.launcherBytes <= 0 || l.launcherBytes > 64 << 20 { return }; let me = Bundle.main.bundleURL, fm = FileManager.default; if !fm.isWritableFile(atPath: me.deletingLastPathComponent().path) || me.path.contains("/AppTranslocation/") { return }
        let d = try u.shop.get(l.launcher); if d.count != l.launcherBytes || sha(d) != l.launcherSha { throw Oops("launcher does not match") }; let t = home.appendingPathComponent("Renew"); try? fm.removeItem(at: t); try fm.createDirectory(at: t, withIntermediateDirectories: true); let z = t.appendingPathComponent("a.zip"); try d.write(to: z); let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/ditto"); p.arguments = ["-x", "-k", z.path, t.path]; try p.run(); p.waitUntilExit(); let n = t.appendingPathComponent("Run It Back.app"); if p.terminationStatus != 0 || !fm.fileExists(atPath: n.path) { throw Oops("launcher did not open up") }
        _ = try fm.replaceItemAt(me, withItemAt: n); try? fm.removeItem(at: t); renewed = true
    }
}

enum Glass {
    static let g: [Character: [Int]] = { var d: [Character: [Int]] = [:]; for s in "A14,17,17,31,17,17,17;B30,17,17,30,17,17,30;C15,16,16,16,16,16,15;D30,17,17,17,17,17,30;E31,16,16,30,16,16,31;F31,16,16,30,16,16,16;G15,16,16,23,17,17,14;H17,17,17,31,17,17,17;I31,4,4,4,4,4,31;J7,2,2,2,2,18,12;K17,18,20,24,20,18,17;L16,16,16,16,16,16,31;M17,27,21,21,17,17,17;N17,25,25,21,19,19,17;O14,17,17,17,17,17,14;P30,17,17,30,16,16,16;Q14,17,17,17,21,18,13;R30,17,17,30,20,18,17;S15,16,16,14,1,1,30;T31,4,4,4,4,4,4;U17,17,17,17,17,17,14;V17,17,17,17,17,10,4;W17,17,17,21,21,27,17;X17,17,10,4,10,17,17;Y17,17,10,4,4,4,4;Z31,1,2,4,8,16,31;014,17,19,21,25,17,14;14,12,4,4,4,4,31;230,1,1,14,16,16,31;330,1,1,14,1,1,30;42,6,10,18,31,2,2;531,16,16,30,1,1,30;614,16,16,30,17,17,14;731,1,1,2,4,8,8;814,17,17,14,17,17,14;914,17,17,15,1,1,14; 0,0,0,0,0,0,0;!4,4,4,4,4,0,4;%24,25,2,4,8,19,3;&12,18,20,8,21,18,13;'4,4,8,0,0,0,0;(2,4,8,8,8,4,2;)8,4,2,2,2,4,8;+0,4,4,31,4,4,0;,0,0,0,0,0,4,8;-0,0,0,31,0,0,0;.0,0,0,0,0,6,6;/0,1,2,4,8,16,0;:0,6,6,0,6,6,0;?14,17,1,2,4,0,4;\"10,10,10,0,0,0,0;#10,31,10,10,31,10,0;*0,4,21,14,21,4,0".components(separatedBy: ";") { d[s.first!] = s.dropFirst().split(separator: ",").map { Int($0)! } }; return d }()
    static func ink(_ a: CGFloat) -> CGColor { CGColor(srgbRed: 37 / 255, green: 17 / 255, blue: 47 / 255, alpha: a) }
}

final class Deck: NSView {
    struct Key { var name: String; var r: CGRect; var hint: String; var travel: CGFloat; var states: Bool; var act: () -> Void; var up = CALayer(), hot = CALayer(), down = CALayer(), box = CALayer(), y: CGFloat = 0, hotA: CGFloat = 0, downA: CGFloat = 0 }
    static let W: CGFloat = 1000, H: CGFloat = 760, Up: CGFloat = 90; let works: Works, k: CGFloat; var keys: [Key] = []; let all = CALayer(), box = CALayer(), boom = CALayer(), lcd = CALayer(), word = CALayer(), playOff = CALayer(), logo = CALayer()
    var sharp = CALayer(), smear = CALayer(), shutter = CALayer(), glow = CALayer(), head = CALayer(), lid = CALayer(), wheel = CALayer(), cogs: [CALayer] = []; let ratio: [CGFloat] = [0.6, -0.6 * 26 / 18, 0.6 * 26 / 12, -0.6, 0.6 * 26 / 18, -0.6], offset: [CGFloat] = [0, 4, 0, 3, 0, 0]
    var life = 0.0, spin = 0.0, speed = 0.0, headAt = 0.0, leaving = -1.0, tipFor = 0.0, dread = 0.0, wheelV = 0.0, wheelA = 0.0, lcdAt = 0.0, loaded = 0.0, beat = 0, tip = "", page = "", note = -1, last = CACurrentMediaTime(), over = -1, held = -1, scratching = false, turning = false, grabbed = CGPoint.zero, angle = 0.0, slide = 0.0, wait = 0.0, wasSmall = "", bands = [Double](repeating: 0, count: 9), wordNow = "", mute = UserDefaults.standard.bool(forKey: "mute"), gone = 0.0, tucked = false, tried = false, shots = 0
    override var isFlipped: Bool { true }; override var acceptsFirstResponder: Bool { true }; override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }

    static var cache: [String: CGImage] = [:]; static func art(_ n: String) -> CGImage? { if let c = cache[n] { return c }; guard let u = Bundle.main.url(forResource: n, withExtension: "png", subdirectory: "Art"), let s = CGImageSourceCreateWithURL(u as CFURL, nil), let i = CGImageSourceCreateImageAtIndex(s, 0, nil) else { return nil }; cache[n] = i; return i }
    func pic(_ n: String, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, in p: CALayer) -> CALayer { let l = CALayer(); l.contents = Deck.art(n); l.contentsGravity = .resize; l.minificationFilter = .trilinear; l.bounds = CGRect(x: 0, y: 0, width: w, height: h); l.position = CGPoint(x: x + w / 2, y: y + Deck.Up + h / 2); p.addSublayer(l); return l }
    func plain(_ p: CALayer) -> CALayer { let l = CALayer(); l.anchorPoint = .zero; l.bounds = CGRect(x: 0, y: 0, width: Deck.W, height: Deck.H); l.position = .zero; p.addSublayer(l); return l }
    var playing: [NSSound] = []; func sound(_ n: String) { if mute { return }; guard let u = Bundle.main.url(forResource: n, withExtension: "wav", subdirectory: "Art"), let s = NSSound(contentsOf: u, byReference: true) else { return }; playing.removeAll { !$0.isPlaying }; playing.append(s); s.play() }

    init(_ w: Works, scale: CGFloat) { works = w; k = scale; super.init(frame: CGRect(x: 0, y: 0, width: Deck.W * scale, height: Deck.H * scale)); wantsLayer = true; build(); addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)) }
    required init?(coder: NSCoder) { fatalError() }
    func build() {
        all.bounds = CGRect(x: 0, y: 0, width: Deck.W, height: Deck.H); all.position = CGPoint(x: bounds.midX, y: bounds.midY); all.isGeometryFlipped = false; layer!.addSublayer(all)
        add("eject", CGRect(x: 520, y: 48, width: 74, height: 44), "EJECT AND CLOSE", 13, false) { [unowned self] in leave() }; add("hold", CGRect(x: 600, y: 48, width: 58, height: 44), "HIDE, KEEP UPDATING", 13, false) { NSApp.hide(nil) }
        _ = pic("works", 0, 0, 1000, 690, in: all); let r: [CGFloat] = [38, 28.2, 20.4]; for (n, x, y) in [(1, 560, 481), (2, 602, 498), (3, 628, 471), (1, 664, 485), (2, 706, 467), (1, 748, 487)] { let q = r[n - 1]; cogs.append(pic("gear\(n)", CGFloat(x) - q, CGFloat(y) - q, q * 2, q * 2, in: all)) }
        let tray = plain(all), m = CAShapeLayer(), hole = CGMutablePath(); hole.addRoundedRect(in: CGRect(x: 72, y: 130 + Deck.Up, width: 412, height: 412), cornerWidth: 34, cornerHeight: 34); hole.addRect(CGRect(x: 40, y: 0, width: 470, height: Deck.Up + 87)); m.path = hole; tray.mask = m
        box.anchorPoint = .zero; box.bounds = tray.bounds; box.position = .zero; tray.addSublayer(box); _ = pic("cart", 70, 128, 416, 416, in: box); sharp = pic("disc", 94, 152, 368, 368, in: box); smear = pic("disc_blur", 94, 152, 368, 368, in: box); _ = pic("disc_light", 94, 152, 368, 368, in: box); shutter = pic("shutter", 398, 274, 82, 126, in: box)
        let frame = plain(all), f = CAShapeLayer(); f.path = CGPath(roundedRect: CGRect(x: 72, y: 130 + Deck.Up, width: 412, height: 412), cornerWidth: 34, cornerHeight: 34, transform: nil); frame.mask = f; boom.anchorPoint = .zero; boom.bounds = frame.bounds; boom.position = .zero; frame.addSublayer(boom); glow = pic("glow", 228, 286, 100, 100, in: boom); _ = pic("rail", 264, 300, 220, 72, in: boom); head = pic("head", 238, 292, 80, 92, in: boom)
        lid = pic("lid", 70, 124, 416, 420, in: all); lid.anchorPoint = CGPoint(x: 0.5, y: 10.0 / 420); lid.position = CGPoint(x: 278, y: 134 + Deck.Up); _ = pic("shell", 0, 0, 1000, 690, in: all); lcd.frame = CGRect(x: 538, y: 210 + Deck.Up, width: 376, height: 80); all.addSublayer(lcd); _ = pic("glare", 520, 194, 250, 80, in: all); _ = pic("jogring", 800, 346, 148, 148, in: all); wheel = pic("jogcap", 832, 378, 84, 84, in: all)
        add("play", CGRect(x: 514, y: 322, width: 282, height: 56), "", 3, false) { [unowned self] in go() }; let p = keys.count - 1; keys[p].down.contents = Deck.art("play_d"); playOff.contents = Deck.art("play_x"); playOff.frame = keys[p].box.bounds; keys[p].box.addSublayer(playOff); word.frame = CGRect(x: 0, y: 0, width: 282, height: 50); keys[p].box.addSublayer(word)
        for (i, q) in [("k_check", "CHECK FOR UPDATES"), ("k_news", "WHAT'S NEW"), (mute ? "k_mute" : "k_sound", "SOUND"), ("k_mend", "CHECK AND MEND FILES")].enumerated() { add(q.0, CGRect(x: 516 + CGFloat(i) * 68, y: 384, width: 58, height: 60), q.1, 2.5, true) { [unowned self] in switch i { case 0: page = ""; sound("slide"); works.look(); case 1: note = -1; turn(1); case 2: mute.toggle(); UserDefaults.standard.set(mute, forKey: "mute"); if let j = keys.firstIndex(where: { $0.hint == "SOUND" }) { let n = mute ? "k_mute" : "k_sound"; keys[j].up.contents = Deck.art(n); keys[j].hot.contents = Deck.art(n + "_h"); keys[j].down.contents = Deck.art(n + "_d") }; say(mute ? "SOUND OFF" : "SOUND ON"); sound("confirm"); default: page = ""; sound("slide"); works.mend() } } }
        logo.contents = Deck.art("logo"); logo.minificationFilter = .trilinear; logo.frame = CGRect(x: 668, y: 2 + Deck.Up, width: 300, height: 198); all.addSublayer(logo); pose(0); step(0)
    }
    func add(_ n: String, _ r: CGRect, _ hint: String, _ travel: CGFloat, _ states: Bool, _ act: @escaping () -> Void) {
        var q = Key(name: n, r: r, hint: hint, travel: travel, states: states, act: act); q.box.bounds = CGRect(origin: .zero, size: r.size); q.box.position = CGPoint(x: r.midX, y: r.midY + Deck.Up); for (l, s) in [(q.up, ""), (q.hot, "_h"), (q.down, "_d")] { l.frame = q.box.bounds; l.minificationFilter = .trilinear; l.contents = s == "" || states ? Deck.art(n + s) : nil; q.box.addSublayer(l) }; q.hot.opacity = 0; q.down.opacity = 0; all.addSublayer(q.box); keys.append(q)
    }
    func live(_ i: Int) -> Bool { keys[i].name != "play" || works.canPlay && !works.playing }

    func go() { if leaving >= 0 { return }; if works.play() { page = ""; sound("confirm"); speed = 1400 } else if !works.canPlay { sound("locked") } }
    func leave() { if leaving >= 0 { return }; leaving = 0; sound("back"); works.u.stop = true }
    func say(_ s: String) { tip = s; tipFor = 1.6 }
    func turn(_ d: Int) { let l = works.notes; if l.isEmpty { say("NO NOTES YET"); return }; sound("jog"); note = page == "" ? 0 : (note + d + l.count) % l.count; page = "NEW \(note + 1)/\(l.count)"; tipFor = 0 }

    // ---- hands
    func at(_ e: NSEvent) -> CGPoint { let p = convert(e.locationInWindow, from: nil); return CGPoint(x: p.x / k, y: p.y / k - Deck.Up) }
    func hit(_ p: CGPoint) -> Int { keys.indices.last { keys[$0].r.contains(p) } ?? -1 }
    func around(_ p: CGPoint, _ x: CGFloat, _ y: CGFloat) -> Double { Double(atan2(p.y - y, p.x - x)) * 180 / .pi }
    override func mouseMoved(with e: NSEvent) { over = hit(at(e)) }; override func mouseExited(with e: NSEvent) { over = -1 }
    override func mouseDown(with e: NSEvent) {
        let p = at(e); grabbed = p; held = hit(p); if held >= 0 { if live(held) { sound("jog") }; return }; if hypot(p.x - 874, p.y - 420) < 74 { turning = true; angle = around(p, 874, 420); dread = 0; return }; if hypot(p.x - 278, p.y - 336) < 179 { scratching = true; angle = around(p, 278, 336); return }; window?.performDrag(with: e)
    }
    override func mouseDragged(with e: NSEvent) {
        let p = at(e); over = hit(p); if turning { let a = around(p, 874, 420), d = near(a - angle); angle = a; wheelA += d; dread += d; if abs(dread) > 38 { turn(dread > 0 ? 1 : -1); dread = 0 } } else if scratching { let a = around(p, 278, 336), d = near(a - angle); angle = a; spin += d; speed = max(-900, min(900, speed * 0.6 + d * 24)); dread += abs(d); if dread > 34 { dread = 0; sound("jog") } }
    }
    override func mouseUp(with e: NSEvent) { let p = at(e); if held >= 0 { let h = held; held = -1; if hit(p) == h && live(h) { keys[h].act() } }; if turning && hypot(p.x - grabbed.x, p.y - grabbed.y) < 4 { let d = p.x < 874 ? -1 : 1; wheelV = Double(d) * 160; turn(d) }; turning = false; scratching = false }
    override func scrollWheel(with e: NSEvent) { dread += Double(e.scrollingDeltaY); wheelA -= Double(e.scrollingDeltaY); if abs(dread) > 24 { turn(dread > 0 ? -1 : 1); dread = 0 } }
    override func keyDown(with e: NSEvent) { switch e.keyCode { case 36, 49, 76: go(); case 53: NSApp.hide(nil); default: super.keyDown(with: e) } }
    func near(_ d: Double) -> Double { d > 180 ? d - 360 : d < -180 ? d + 360 : d }

    // ---- the works
    func ease(_ t: Double) -> Double { let t = max(0, min(1, t)); return t * t * (3 - 2 * t) }; func land(_ t: Double) -> Double { let t = max(0, min(1, t)); return t < 0.72 ? pow(t / 0.72, 2.2) : 1 - 0.035 * sin((t - 0.72) / 0.28 * .pi) }
    func pose(_ t: Double) {
        let o = leaving; var inn = land((t - 0.35) / 0.75), open = ease((t - 1.18) / 0.3), arm = ease((t - 1.36) / 0.45), shut = ease((t - 1.72) / 0.4), see = ease(t / 0.3), size = 0.94 + 0.06 * ease(t / 0.35); if o >= 0 { shut = min(shut, 1 - ease((o - 0.06) / 0.24)); arm = min(arm, 1 - ease((o - 0.14) / 0.26)); open = min(open, 1 - ease((o - 0.15) / 0.25)); inn = min(inn, 1 - ease((o - 0.42) / 0.42)); see = 1 - ease((o - 0.8) / 0.25); size = 1 - 0.05 * ease((o - 0.8) / 0.25) }
        box.position = CGPoint(x: 0, y: -(1 - inn) * 420); shutter.transform = CATransform3DMakeTranslation(0, -96 * open, 0); boom.position = CGPoint(x: 226 * (1 - arm), y: 0); lid.transform = CATransform3DMakeScale(1, 0.04 + 0.96 * shut, 1); lid.opacity = Float(0.25 + 0.75 * shut); let s = CGFloat(size) * k; all.transform = CATransform3DMakeScale(s, s, 1); all.opacity = Float(see); loaded = open * inn * arm
    }
    func rot(_ l: CALayer, _ a: Double) { l.transform = CATransform3DMakeRotation(CGFloat(a.truncatingRemainder(dividingBy: 360)) * .pi / 180, 0, 0, 1) }
    func tick() {
        let now = CACurrentMediaTime(), dt = min(0.05, now - last); last = now; CATransaction.begin(); CATransaction.setDisableActions(true); step(dt); CATransaction.commit(); if leaving > 1.08 { NSApp.terminate(nil) }
        if works.playing { gone += dt; if gone > 1.6 && !tucked { tucked = true; NSApp.hide(nil) } } else { gone = 0; if tucked { tucked = false; NSApp.unhide(nil); NSApp.activate(ignoringOtherApps: true) } }
        if args.contains("-quietplay") && !tried && life > 5 && works.canPlay { tried = true; go() }
    }
    func step(_ dt: Double) {
        life += dt; if leaving >= 0 { leaving += dt }; pose(life); if beat == 0 && life > 0.35 { beat = 1; sound("slide") }; if beat == 1 && life > 1.72 { beat = 2; sound("confirm") }
        let m = works.mood, u = works.u, pulling = ["first", "update", "mend"].contains(m) && !works.playing, wire = pulling && u.stage == .downloading; let part = max(0, min(1, u.pieces > 0 ? u.total > 0 && wire ? Double(u.done) / Double(u.total) : Double(u.piecesDone) / Double(u.pieces) : 0)), out = loaded < 0.98 || leaving >= 0
        let want: Double = out ? 0 : works.playing ? 1300 : wire ? 900 : pulling || m == "swap" ? 620 : m == "check" ? 420 : m == "stuck" || m == "empty" ? 26 : 74; if !scratching { speed += (want - speed) * min(1, dt * (want > speed ? 1.5 : 1.9)); spin += speed * dt } else { speed *= max(0, 1 - dt * 3) }
        rot(sharp, spin); rot(smear, spin); let fog = max(0, min(1, (abs(speed) - 380) / 380)); smear.opacity = Float(fog); sharp.opacity = Float(1 - fog * 0.75); for i in 0..<6 { rot(cogs[i], spin * 0.42 * Double(ratio[i]) + Double(offset[i])) }
        let to: Double = out ? 0 : wire ? part : pulling ? 0.5 + 0.45 * sin(life * 5.2) : m == "check" ? 0.5 + 0.4 * sin(life * 3.4) : m == "swap" ? 1 : works.playing ? 0.12 + 0.8 * (life * 0.03).truncatingRemainder(dividingBy: 1) : 0.16; headAt += (to - headAt) * min(1, dt * (wire ? 5 : 7)); let hx = CATransform3DMakeTranslation(CGFloat(62 + headAt * 96 + (wire ? sin(life * 47) * 0.35 : 0)), 0, 0); head.transform = hx; glow.transform = hx; glow.opacity = Float(out ? 0 : wire ? 0.8 + 0.2 * sin(life * 31) : pulling || m == "check" || m == "swap" ? 0.55 : works.playing ? 0.7 : 0.22)
        let can = works.canPlay && !works.playing; for i in keys.indices { let on = live(i), h = held == i && over == i || held == i; keys[i].y += ((h && on ? keys[i].travel : 0) - keys[i].y) * CGFloat(min(1, dt * 32)); keys[i].box.transform = CATransform3DMakeTranslation(0, keys[i].y, 0); if keys[i].states { keys[i].hotA += ((over == i && on ? 1 : 0) - keys[i].hotA) * CGFloat(min(1, dt * 14)); keys[i].downA = h && on ? 1 : max(0, keys[i].downA - CGFloat(dt * 9)); keys[i].hot.opacity = Float(keys[i].hotA); keys[i].down.opacity = Float(keys[i].downA) } else if keys[i].name == "play" { keys[i].up.opacity = can ? 1 : 0; keys[i].down.opacity = can && h ? 1 : 0; playOff.opacity = can ? 0 : 1 }; if over == i && held != i && keys[i].hint != "" { tip = keys[i].hint; tipFor = max(tipFor, 0.12) } }
        if !turning && abs(wheelV) > 1 { wheelA += wheelV * dt; wheelV *= max(0, 1 - dt * 6) }; rot(wheel, wheelA)
        let t = works.playing ? "PLAYING" : can ? "PLAY" : pulling ? wire ? "\(Int(part * 100))%" : "LOADING" : m == "swap" ? "ALMOST" : m == "empty" ? "SOON" : m == "stuck" ? "WAITING" : "ONE SEC"; if t != wordNow { wordNow = t; word.contents = letter(t) }; word.opacity = can || works.playing ? 1 : 0.6
        tipFor -= dt; lcdAt += dt; if lcdAt < 0.066 && dt > 0 { return }; let lt = lcdAt; lcdAt = 0; let lit = loaded > 0.5 && leaving < 0.4; for i in 0..<9 { let x = Double(i), v = !lit ? 0 : wire ? 3 + 8 * Double.random(in: 0...1) : works.playing ? 2 + 9 * abs(sin(life * (2.1 + x * 0.37) + x * 1.7)) : pulling || m == "check" ? 2 + 5 * abs(sin(life * 6 - x * 0.7)) : m == "ready" ? 1.4 + 2.2 * abs(sin(life * 1.3 + x * 0.8)) : 1; bands[i] += (v - bands[i]) * (v > bands[i] ? 0.75 : 0.35) }
        var a = works.line, b = works.under, bar = -1.0; if pulling { bar = part; if wire { a = m == "mend" ? "MENDING" : m == "first" ? "DOWNLOADING" : "UPDATING"; b = amount(u) } } else if m == "swap" { bar = 1 }; if page != "" && note >= 0 && note < works.notes.count { a = page; b = works.notes[note] }; if tipFor > 0 { b = tip }; if !lit { a = leaving >= 0 ? "SEE YA" : "HELLO"; b = ""; bar = -1 }
        let wide = Double(b.count * 12); if b != wasSmall { wasSmall = b; slide = 0; wait = 0 }; if wide > 270 { wait += lt; if wait > 1.4 { let s = slide; slide += lt * 62; if slide > wide + 30 { slide = -270 } else if s < 0 && slide >= 0 { slide = 0; wait = 0 } } }; lcd.contents = glass(a, b, bar)
    }
    func amount(_ u: Updater) -> String { let d = Double(u.done) / 1048576, t = Double(u.total) / 1048576, f = t > 100 ? "%.0f/%.0f MB" : "%.1f/%.1f MB", left = u.speed > 1000 ? Double(u.total - u.done) / u.speed : -1; return String(format: f, d, t) + (left < 0 ? "" : left < 60 ? "  \(max(1, Int(left))) SEC" : "  \(Int((left / 60).rounded(.up))) MIN") }
    func canvas(_ w: Int, _ h: Int) -> CGContext { let c = CGContext(data: nil, width: w * 2, height: h * 2, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!; c.translateBy(x: 0, y: CGFloat(h * 2)); c.scaleBy(x: 2, y: -2); return c }
    func glass(_ a: String, _ b: String, _ bar: Double) -> CGImage? {
        let c = canvas(376, 80); func text(_ s: String, _ x0: CGFloat, _ y: CGFloat, _ p: CGFloat, _ to: CGFloat) { var x = x0; for ch in s.uppercased() { let r = Glass.g[ch == "\u{2019}" ? "'" : ch] ?? Glass.g["?"]!; if x > -6 * p && x < to { for i in 0..<7 { for j in 0..<5 where r[i] >> (4 - j) & 1 != 0 { let q = x + CGFloat(j) * p; if q >= 0 && q + p <= to { c.fill(CGRect(x: q, y: y + CGFloat(i) * p, width: p - 0.5, height: p - 0.5)) } } } }; x += 6 * p } }
        c.setFillColor(Glass.ink(0.92)); text(String(a.prefix(15)), 0, 0, 3, 275); text(b, CGFloat(-(slide / 2).rounded(.down) * 2), 32, 2, 272); if bar >= 0 { for i in 0..<30 { c.setFillColor(Glass.ink(Double(i) < 30 * bar ? 0.92 : 0.1)); c.fill(CGRect(x: CGFloat(i) * 9, y: 58, width: 7.2, height: 17)) } }; for i in 0..<9 { for j in 0..<11 { c.setFillColor(Glass.ink(Double(j) < bands[i] ? 0.92 : 0.1)); c.fill(CGRect(x: 286 + CGFloat(i) * 10, y: 71 - CGFloat(j) * 6, width: 8, height: 4)) } }; return c.makeImage()
    }
    func letter(_ s: String) -> CGImage? { let c = CGContext(data: nil, width: 564, height: 100, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!; let f = NSFont(name: "BarlowCondensed-BoldItalic", size: 62) ?? NSFont.boldSystemFont(ofSize: 50), t = NSAttributedString(string: s, attributes: [.font: f, .foregroundColor: NSColor(srgbRed: 42 / 255, green: 16 / 255, blue: 54 / 255, alpha: 1)]); let l = CTLineCreateWithAttributedString(t), r = CTLineGetBoundsWithOptions(l, .useGlyphPathBounds); c.textPosition = CGPoint(x: (564 - r.width) / 2 - r.minX, y: (100 - r.height) / 2 - r.minY); CTLineDraw(l, c); return c.makeImage() }
}

final class Pane: NSWindow { override var canBecomeKey: Bool { true }; override var canBecomeMain: Bool { true } }
final class Main: NSObject, NSApplicationDelegate {
    var window: Pane!, deck: Deck!, timer: Timer!, works: Works!
    func applicationDidFinishLaunching(_ n: Notification) {
        if moveIn() { return }; try? FileManager.default.createDirectory(at: home, withIntermediateDirectories: true); if let f = Bundle.main.url(forResource: "face", withExtension: "ttf", subdirectory: "Art") { CTFontManagerRegisterFontsForURL(f as CFURL, .process, nil) }
        do { works = Works(try Updater(home: home, from: arg("-from") ?? "https://github.com/slimbudoo/RUN-IT-BACK/releases/download/unity/")) } catch { NSApp.terminate(nil); return }
        let bar = NSMenu(), a = NSMenuItem(), sub = NSMenu(); sub.addItem(withTitle: "Hide Run It Back", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h"); sub.addItem(withTitle: "Quit Run It Back", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"); a.submenu = sub; bar.addItem(a); NSApp.mainMenu = bar
        let v = NSScreen.main?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900), k = min(1, min(v.width * 0.62 / Deck.W, v.height * 0.8 / Deck.H)), s = CGSize(width: Deck.W * k, height: Deck.H * k); window = Pane(contentRect: CGRect(x: v.midX - s.width / 2, y: v.midY - s.height / 2, width: s.width, height: s.height), styleMask: [.borderless], backing: .buffered, defer: false); window.isOpaque = false; window.backgroundColor = .clear; window.hasShadow = false; window.title = "Run It Back"; window.isReleasedWhenClosed = false; deck = Deck(works, scale: k); window.contentView = deck; window.makeKeyAndOrderFront(nil); window.makeFirstResponder(deck); NSApp.activate(ignoringOtherApps: true); works.start(); timer = Timer(timeInterval: 1 / 60, repeats: true) { _ in self.deck.tick() }; RunLoop.main.add(timer, forMode: .common)
    }
    /// First time only: settles into the Applications folder in your home, with an alias on the desktop, so it can keep itself up to date.
    func moveIn() -> Bool {
        if testing || args.contains("-stay") { return false }; let fm = FileManager.default, me = Bundle.main.bundleURL, apps = fm.homeDirectoryForCurrentUser.appendingPathComponent("Applications"), to = apps.appendingPathComponent("Run It Back.app"); if me.standardizedFileURL.path == to.standardizedFileURL.path || me.path.hasPrefix("/Applications/") { return false }
        do { try fm.createDirectory(at: apps, withIntermediateDirectories: true); let there = Int((NSDictionary(contentsOf: to.appendingPathComponent("Contents/Info.plist"))?["CFBundleVersion"] as? String) ?? "") ?? -1; if there < myVersion { let t = apps.appendingPathComponent(".Run It Back.new.app"); try? fm.removeItem(at: t); try fm.copyItem(at: me, to: t); if fm.fileExists(atPath: to.path) { _ = try fm.replaceItemAt(to, withItemAt: t) } else { try fm.moveItem(at: t, to: to) } }; let d = fm.urls(for: .desktopDirectory, in: .userDomainMask)[0].appendingPathComponent("Run It Back"); if !fm.fileExists(atPath: d.path) { try? fm.createSymbolicLink(at: d, withDestinationURL: to) } } catch { return false }
        let c = NSWorkspace.OpenConfiguration(); c.createsNewApplicationInstance = true; NSWorkspace.shared.openApplication(at: to, configuration: c) { _, _ in DispatchQueue.main.async { NSApp.terminate(nil) } }; return true
    }
    func applicationShouldHandleReopen(_ s: NSApplication, hasVisibleWindows f: Bool) -> Bool { window?.makeKeyAndOrderFront(nil); return true }
    func applicationWillTerminate(_ n: Notification) { works?.end() }
}
