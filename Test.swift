func imageOf(_ v: NSView, _ file: String) throws {
    v.layoutSubtreeIfNeeded()
    guard let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return }
    v.cacheDisplay(in: v.bounds, to: rep)
    try rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "build/" + file + ".png"))
}
func sliders(in view: NSView) -> [NSSlider] {
    if let slider = view as? NSSlider { return [slider] }
    return view.subviews.flatMap { sliders(in: $0) }
}
func sliderTest(_ page: Page, _ index: Int, _ key: String, _ maxV: Int, _ scale: Double, _ inverse: Bool = false)
    throws -> Bool
{
    openSettings(page)
    waitUI(0.6)
    guard let view = preferences.window?.contentView else { return false }
    try imageOf(view, "settings-\(key)")
    let all = sliders(in: view)
    print("controls", key, all.map { ($0.minValue, $0.maxValue, $0.numberOfTickMarks) })
    guard index < all.count else { return false }
    let s = all[index]
    guard s.minValue == 0, s.maxValue == Double(maxV), s.numberOfTickMarks == 11, s.isContinuous else {
        return false
    }
    for n in [0, maxV, maxV / 2 + 3] {
        s.doubleValue = Double(n)
        _ = s.sendAction(s.action, to: s.target)
        waitUI(0.04)
        let v = pref.double(forKey: key)
        if abs((inverse ? 1 - v : v) * scale - Double(n)) > 0.000001 {
            print("value mismatch", key, v, n); return false
        }
        let encoded = try JSONEncoder().encode(Options())
        try JSONDecoder().decode(Options.self, from: encoded).apply()
    }
    return true
}
func checkLogic() -> Bool {
    var c = HoverClock()
    guard !c.update(id: 11, now: 0, delay: 0.15), !c.update(id: 11, now: 0.149, delay: 0.15),
        c.update(id: 11, now: 0.150, delay: 0.15),
        !c.update(id: 12, now: 1, delay: 1), c.update(id: 12, now: 2, delay: 1), c.update(id: 33, now: 8, delay: 0)
    else { return false }
    for w in stride(from: 121, through: 2560, by: 25) {
        for h in [26, 30, 42] {
            for k in [0, 1, 4, 10] {
                let l = StripLayout(
                    width: CGFloat(w), h: CGFloat(h), desired: [110, 160, 200, 200, 190], offset: k,
                    buttonsAtEnd: false)
                guard l.buttons.last!.maxX <= CGFloat(w), l.tiles.last!.maxX < l.buttons.first!.minX else {
                    return false
                }
                for (i, b) in l.tiles.enumerated() {
                    if b.width <= 0 || b.width > 200 || l.tab(b.midX) != i + l.offset { return false }
                }
            }
        }
    }
    print("Timing and width limits PASS")
    return true
}
func waitUI(_ seconds: Double = 0.35) { RunLoop.current.run(until: Date().addingTimeInterval(seconds)) }
if CommandLine.arguments.count > 1 {
    app.setActivationPolicy(.regular)
    let w = NSWindow(
        contentRect: CGRect(x: 140, y: 150, width: 450, height: 300),
        styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
    w.title = CommandLine.arguments[1]
    w.makeKeyAndOrderFront(nil)
    app.activate(ignoringOtherApps: true)
    Timer.scheduledTimer(withTimeInterval: 32, repeats: false) { _ in exit(0) }
    app.run()
}
func testRender() throws -> Bool {
    let anchor = panel()
    anchor.setFrame(CGRect(x: 120, y: 130, width: 760, height: 420), display: true)
    anchor.orderFrontRegardless()
    defer { anchor.orderOut(nil) }
    let sample = [Tab(sample: "规划 macOS 标签式窗口整合与多应用协作", id: 10), Tab(sample: "WorkBuddy", id: UInt32(anchor.windowNumber))]
    let g = Group(sample, anchor.frame)
    var writes = [CGRect]()
    sample[1].writer.simulated = { r in
        Thread.sleep(forTimeInterval: 0.003)
        writes.append(r)
    }
    defer { g.dissolve() }
    g.active = sample[1]; g.position(); g.view.reveal()
    g.bar.orderFrontRegardless()
    waitUI(0.15)
    try imageOf(g.view, "render-dark")
    try imageOf(g.bridge, "join")
    let l = g.view.geometry
    guard l.tiles.count == 2, l.tiles[0].width == 200, l.tiles[1].width < 160, g.join.ignoresMouseEvents,
        g.bar.frame.minY == g.join.frame.maxY
    else { return false }
    g.active = sample[0]
    NSApp.appearance = NSAppearance(named: .aqua); g.redraw()
    waitUI(0.15)
    try imageOf(g.view, "render-light")
    let start = g.rect
    for step in 1...120 {
        let next = start.offsetBy(dx: CGFloat(step), dy: CGFloat(step))
        g.follow(next, except: sample[0])
        if g.bar.frame.minY != next.maxY || g.join.frame.maxY != next.maxY || g.bar.frame.minX != next.minX {
            return false
        }
    }
    waitUI(0.15); sample[1].writer.settle()
    print("simulated follower writes", writes.count, "of 120. Last position matched", writes.last == flip(g.rect))
    g.active = sample[1]
    guard [g.bar, g.join, g.divider].allSatisfy({ $0.collectionBehavior.contains(.moveToActiveSpace) })
    else { return false }
    g.sync([], false)
    guard !g.bar.isVisible, !g.join.isVisible, !g.divider.isVisible else { return false }
    g.sync([sample[1].id, sample[0].id], false)
    guard g.bar.isVisible, g.join.isVisible, !g.divider.isVisible else { return false }
    return writes.last == flip(g.rect) && writes.count < 120
}
func testDragGeometry() -> Bool {
    func tile(_ id: UInt32, _ x: CGFloat, _ y: CGFloat) -> Surface {
        Surface(id: id, pid: 100, frame: CGRect(x: x, y: y, width: 420, height: 310))
    }
    let a = tile(1, 50, 100), b = tile(2, 50, 100)
    guard Surface.identify(0, pid: 100, frame: a.frame, stack: [a]) == a.id,
        Surface.identify(0, pid: 100, frame: a.frame, stack: [a, b]) == nil,
        Surface.identify(1, pid: 101, frame: a.frame, stack: [a]) == nil
    else { return false }
    let p = CGPoint(x: 260, y: 400)
    var path = DragPath(p, [a, b])
    guard path.moved(at: CGPoint(x: 280, y: 400), stack: [a, b]) == nil else { return false }
    guard path.moved(at: CGPoint(x: 280, y: 400), stack: [a, tile(2, 70, 100)])?.id == 2 else { return false }
    guard path.moved(at: CGPoint(x: 280, y: 400), stack: [tile(1, 70, 100)]) == nil else { return false }
    let resize = Surface(id: 1, pid: 100, frame: CGRect(x: 50, y: 100, width: 420, height: 334))
    var resized = DragPath(p, [a])
    guard resized.moved(at: CGPoint(x: 260, y: 424), stack: [resize]) == nil else { return false }
    guard dragModifierHeld(.shift), !dragModifierHeld(.control) else { return false }
    print("Overlap, stationary, resize and modifier checks PASS")
    return true
}
func exerciseDrag(_ source: Tab, _ target: Tab, delay: Double) -> Bool {
    let d = Drag()
    let oldDelay = pref.double(forKey: "delay")
    pref.set(delay, forKey: "delay")
    defer { pref.set(oldDelay, forKey: "delay"); d.reset(); for group in groups { group.dissolve() } }
    let area = NSScreen.main!.visibleFrame
    let a = CGRect(x: area.minX + 40, y: area.minY + 45, width: 400, height: 330)
    let b = CGRect(x: area.minX + min(505, area.width - 460), y: area.minY + 80, width: 420, height: 360)
    target.place(b); target.raise(); source.place(a); source.raise()
    waitUI(0.20)
    guard let start = source.frame, let goal = target.frame else { return false }
    let down = CGPoint(x: start.midX, y: start.maxY - 10)
    let end = CGPoint(x: goal.midX, y: goal.maxY - 70)
    let initialStack = Surface.visible()
    guard initialStack.contains(where: { $0.matches(source) }),
        initialStack.contains(where: { $0.matches(target) })
    else { return false }
    d.begin(at: down, stack: initialStack)
    d.track(at: end, stack: initialStack, now: 0, modifier: true)
    guard !d.ready else { return false }
    source.place(start.offsetBy(dx: end.x - down.x, dy: end.y - down.y))
    waitUI(0.08)
    let stack = Surface.visible()
    d.track(at: end, stack: stack, now: 1, modifier: false)
    guard !d.ready else { return false }
    d.track(at: end, stack: stack, now: 2, modifier: true)
    guard d.target?.matches(target) == true, d.ready == (delay == 0) else {
        print("wrong preview candidate"); return false
    }
    d.track(at: end, stack: stack, now: 2 + delay, modifier: true)
    guard d.ready, d.overlay.isVisible, d.overlay.ignoresMouseEvents, d.overlay.frame == goal else { return false }
    d.track(at: end, stack: stack, now: 4, modifier: false)
    guard !d.ready, !d.overlay.isVisible else { return false }
    d.track(at: end, stack: stack, now: 5, modifier: true)
    d.track(at: end, stack: stack, now: 5 + delay, modifier: true)
    d.end(at: end, stack: stack)
    waitUI(0.45)
    guard !d.overlay.isVisible, groups.count == 1, let g = groups.first, g.tabs.count == 2,
        g.active.id == source.id, g.bar.isVisible, source.frame == target.frame
    else { print("merge failed"); return false }
    print("Drag preview, cancel, release, group PASS", source.id, "to", target.id, delay)
    return true
}

func test() throws -> Bool {
    print("AX:", AXIsProcessTrusted(), "ID:", windowIDProc != nil)
    guard checkLogic(), testDragGeometry() else { return false }

    pref.set(0.50, forKey: "opacity"); pref.set(26, forKey: "height")
    pref.set(200, forKey: "maxWidth")
    pref.set(0.15, forKey: "delay")
    pref.set("NSAppearanceNameDarkAqua", forKey: "appearance")
    applyStyle()
    guard try sliderTest(.tabs, 0, "opacity", 100, 100, true),
        try sliderTest(.grouping, 0, "delay", 1000, 1000)
    else { return false }
    pref.set(0.5, forKey: "opacity")
    preferences.window?.orderOut(nil)
    guard try testRender() else { return false }
    if (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool == true
        || !AXIsProcessTrusted()
    {
        print("SKIPPED cross-process test (requires unlocked AX session)")
        return true
    }
    applyStyle()
    let procs = [Process(), Process()]
    defer { for p in procs where p.isRunning { p.terminate() } }
    for (i, p) in procs.enumerated() {
        p.executableURL = URL(fileURLWithPath: "build/Helper\(i)")
        p.arguments = ["TabNest Test \(i)"]; try p.run()
    }
    var ts = [Tab]()
    for _ in 0..<16 {
        waitUI(0.25)
        ts = procs.flatMap { windows($0.processIdentifier) }
        if ts.count == 2 { break }
    }
    if ts.count != 2 {
        for p in procs {
            let w = read(AXUIElementCreateApplication(p.processIdentifier), "AXWindows") as? [AXUIElement] ?? []
            print(
                "helper", p.isRunning, NSRunningApplication(processIdentifier: p.processIdentifier) != nil,
                w.count, w.map { number($0) }, w.map { visibleIDs().contains(number($0)) },
                w.map { read($0, "AXSubrole") as? String ?? "-" })
        }
    }
    print("found", ts.count, ts.map { $0.id })
    guard ts.count == 2 else { return false }
    guard exerciseDrag(ts[0], ts[1], delay: 0.072), exerciseDrag(ts[1], ts[0], delay: 0) else { return false }
    ts[0].alias = "规划 macOS 标签式窗口整合与多应用协作"
    ts[1].alias = "WorkBuddy"
    let g = Group(ts, CGRect(x: 120, y: 130, width: 760, height: 420))
    g.select(ts[1]); waitUI()
    try imageOf(g.view, "strip-dark")
    print("frames", g.view.geometry.tiles)
    let order = visibleIDs()
    print(
        "layer order", order.firstIndex(of: UInt32(g.bar.windowNumber)) as Any,
        order.firstIndex(of: ts[1].id) as Any, order.firstIndex(of: UInt32(g.join.windowNumber)) as Any)
    guard g.join.ignoresMouseEvents, g.join.isVisible, g.join.frame.maxY == g.rect.maxY,
        g.view.geometry.tiles[0].width == 200, g.view.geometry.tiles[1].width < 160,
        g.focused === ts[1]
    else { return false }
    print("group", ts.map { $0.frame! }, g.bar.frame, g.bar.isVisible)
    guard ts.allSatisfy({ $0.frame == g.rect }), g.bar.isVisible else { return false }
    let ids = visibleIDs().filter { $0 == ts[0].id || $0 == ts[1].id }
    print("front", ids)
    guard ids.first == ts[1].id else { return false }
    g.select(ts[0]); waitUI()
    guard visibleIDs().first(where: { $0 == ts[0].id || $0 == ts[1].id }) == ts[0].id else { return false }
    pref.set("NSAppearanceNameAqua", forKey: "appearance")
    applyStyle(); waitUI()
    try imageOf(g.view, "strip-light")
    guard g.focused === ts[0] else { return false }
    let tracker = MoveTracker()
    tracker.moving = g
    let origin = g.rect
    var tracked = 0
    for i in 1...28 {
        let f = origin.offsetBy(dx: CGFloat(i * 3), dy: CGFloat(i))
        ts[0].place(f); tracker.sample(); waitUI(0.012)
        if ts[1].frame == f && g.bar.frame.minY == f.maxY && g.bar.frame.minX == f.minX { tracked += 1 }
    }
    tracker.stop(); waitUI()
    print("in-motion matches", tracked, "/ 28")
    guard tracked > 0, ts[0].frame == ts[1].frame, g.bar.frame.minY == g.rect.maxY else { return false }
    let f = g.rect.insetBy(dx: 20, dy: 15)
    ts[0].place(f); waitUI(); g.sync(visibleIDs(), true); waitUI()
    print("resize", ts.map { $0.frame! })
    guard ts.allSatisfy({ $0.frame == f }) else { return false }
    g.second = ts[1]; g.select(ts[0]); waitUI()
    print("split", ts.map { $0.frame! })
    guard ts[0].frame!.maxX + 6 == ts[1].frame!.minX else { return false }
    g.vertical = true; g.layout(); waitUI()
    print("vertical", ts.map { $0.frame! })
    guard ts[1].frame!.maxY + 6 == ts[0].frame!.minY else { return false }
    let data = try JSONEncoder().encode(g.saved)
    let saved = try JSONDecoder().decode(Saved.self, from: data)
    g.dissolve(); waitUI()
    print("end", groups.count, saved.tabs.count, ts.map { $0.frame! }, f)
    return !g.join.isVisible && groups.isEmpty && saved.tabs.count == 2 && ts.allSatisfy { $0.frame == f }
}
let ok = try test()
pref.removePersistentDomain(forName: testDomain)
print(ok ? "PASS" : "FAIL")
exit(ok ? 0 : 1)
