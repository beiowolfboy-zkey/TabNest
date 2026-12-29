import Cocoa
import UniformTypeIdentifiers
import ServiceManagement

#if TEST
    let testDomain = "local.tabnest.tests." + UUID().uuidString
    let pref = UserDefaults(suiteName: testDomain)!
#else
    let pref = UserDefaults.standard
#endif
let zh = Locale.preferredLanguages.first?.hasPrefix("zh") == true
func L(_ cn: String, _ en: String) -> String { zh ? cn : en }
let colors: [NSColor] = [
    .controlAccentColor, .systemBlue, .systemPurple, .systemPink, .systemOrange, .systemGreen, .systemTeal,
    .systemGray,
]
let colorNames = [
    L("默认", "Default"), L("蓝", "Blue"), L("紫", "Purple"), L("粉", "Pink"), L("橙", "Orange"), L("绿", "Green"),
    L("青", "Teal"), L("灰", "Gray"),
]
var height: CGFloat { CGFloat(pref.integer(forKey: "height")) }
var ceilingY: CGFloat { NSScreen.screens.first?.frame.maxY ?? 0 }
func flip(_ r: CGRect) -> CGRect { CGRect(x: r.minX, y: ceilingY - r.maxY, width: r.width, height: r.height) }
func screenFor(_ r: CGRect) -> NSScreen {
    NSScreen.screens.max { a, b in
        func area(_ s: NSScreen) -> CGFloat { let i = s.frame.intersection(r); return i.width * i.height }
        return area(a) < area(b)
    }!
}
func fit(_ rect: CGRect, _ screen: NSScreen? = nil) -> CGRect {
    let v = (screen ?? screenFor(rect)).visibleFrame
    let w = min(rect.width, v.width), h = min(rect.height, v.height - height)
    return CGRect(
        x: max(v.minX, min(rect.minX, v.maxX - w)), y: max(v.minY, min(rect.minY, v.maxY - height - h)), width: w,
        height: h
    ).integral
}
func read(_ e: AXUIElement, _ key: String) -> CFTypeRef? {
    var val: CFTypeRef?
    AXUIElementCopyAttributeValue(e, key as CFString, &val)
    return val
}
func frameOf(_ e: AXUIElement) -> CGRect? {
    guard let p = read(e, "AXPosition"), let s = read(e, "AXSize"), CFGetTypeID(p) == AXValueGetTypeID(),
        CFGetTypeID(s) == AXValueGetTypeID()
    else { return nil }
    var r = CGRect.zero
    guard AXValueGetValue(p as! AXValue, .cgPoint, &r.origin), AXValueGetValue(s as! AXValue, .cgSize, &r.size)
    else { return nil }
    return flip(r)
}
typealias WindowIDProc = @convention(c) (AXUIElement, UnsafeMutablePointer<CGWindowID>) -> AXError
let windowIDProc: WindowIDProc? = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "_AXUIElementGetWindow").map {
    unsafeBitCast($0, to: WindowIDProc.self)
}
func number(_ e: AXUIElement) -> UInt32 {
    var id: UInt32 = 0
    _ = windowIDProc?(e, &id)
    return id
}
func visibleIDs() -> [UInt32] {
    let list =
        CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], 0) as? [[String: Any]] ?? []
    return list.compactMap { ($0["kCGWindowLayer"] as? Int) == 0 ? $0["kCGWindowNumber"] as? UInt32 : nil }
}
struct Record: Codable {
    var bundle: String, title: String, alias: String, color: Int
}
// A slow accessibility client must never leave a queue of stale positions.
// Each follower has one in-flight write and one replaceable destination.
final class FollowWriter: @unchecked Sendable {
    private let lock = NSLock()
    private let worker = DispatchQueue(label: "local.tabnest.motion", qos: .userInteractive)
    private let ax: AXUIElement
    private var next: CGRect?
    private var running = false
    private var size: CGSize?
    #if TEST
        var simulated: ((CGRect) -> Void)?
    #endif
    init(_ ax: AXUIElement) { self.ax = ax }
    func push(_ rect: CGRect, from original: CGSize) {
        lock.lock()
        next = flip(rect)
        if running { lock.unlock(); return }
        if size == nil { size = original }
        running = true; lock.unlock()
        worker.async { [self] in
            while true {
                lock.lock()
                guard var job = next else { running = false; lock.unlock(); return }
                next = nil; lock.unlock()
                #if TEST
                    if let simulated = simulated { simulated(job); continue }
                #endif
                if size != job.size {
                    AXUIElementSetAttributeValue(ax, "AXSize" as CFString, AXValueCreate(.cgSize, &job.size)!)
                    size = job.size
                }
                AXUIElementSetAttributeValue(ax, "AXPosition" as CFString, AXValueCreate(.cgPoint, &job.origin)!)
            }
        }
    }
    func settle() {
        lock.lock()
        next = nil
        let busy = running; lock.unlock()
        if busy { worker.sync {} }
        size = nil
    }
}
final class MoveTracker {
    weak var moving: Group?
    var timer: Timer?
    func begin(_ group: Group) {
        if moving === group { return }
        stop()
        moving = group
        let t = Timer(timeInterval: 1.0 / 120, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            if NSEvent.pressedMouseButtons & 1 == 0 { self.stop() } else { self.sample() }
        }
        timer = t; RunLoop.main.add(t, forMode: .common)
    }
    func sample() {
        guard let g = moving, !g.hidden, !g.view.dragging, g.second == nil, let actual = g.active.frame,
            actual != g.rect
        else { return }
        g.follow(actual, except: g.active)
    }
    func stop() {
        timer?.invalidate(); timer = nil
        guard let g = moving else { return }
        moving = nil
        if g.needsSync && groups.contains(where: { $0 === g }) {
            g.rect = fit(g.active.frame ?? g.rect); g.layout()
        }
    }
}

final class Tab {
    lazy var writer = FollowWriter(ax)
    let ax: AXUIElement, app: NSRunningApplication, id: UInt32
    var title: String, alias = "", color = 0
    var name: String { app.localizedName ?? "App" }
    var bundle: String { app.bundleIdentifier ?? name }
    var label: String { alias.isEmpty ? (title.isEmpty ? name : title) : alias }
    var record: Record { Record(bundle: bundle, title: title, alias: alias, color: color) }
    var frame: CGRect? { frameOf(ax) }
    var minimized: Bool { read(ax, "AXMinimized") as? Bool == true }
    var full: Bool { read(ax, "AXFullScreen") as? Bool == true }
    #if TEST
        init(sample title: String, id: UInt32) {
            app = .current; self.title = title; self.id = id; ax = AXUIElementCreateApplication(getpid())
        }
    #endif
    init(_ e: AXUIElement, _ a: NSRunningApplication, id windowID: CGWindowID) {
        AXUIElementSetMessagingTimeout(e, 0.15)
        ax = e; app = a; id = windowID; title = read(e, "AXTitle") as? String ?? ""
        color = (pref.dictionary(forKey: "rules")?[bundle] as? Int) ?? 0
    }
    func place(_ rect: CGRect) {
        writer.settle()
        guard let old = frame, old != rect, !full, !minimized else { return }
        var r = flip(rect)
        func move() {
            AXUIElementSetAttributeValue(ax, "AXPosition" as CFString, AXValueCreate(.cgPoint, &r.origin)!)
        }
        if rect.origin != old.origin { move() }
        if rect.size != old.size {
            AXUIElementSetAttributeValue(ax, "AXSize" as CFString, AXValueCreate(.cgSize, &r.size)!)
            move()
            // AppKit can clamp growth against the old screen edge until after the move.
            if frame?.size != rect.size {
                AXUIElementSetAttributeValue(ax, "AXSize" as CFString, AXValueCreate(.cgSize, &r.size)!)
                move()
            }
        }
    }
    func raise() {
        if minimized { AXUIElementSetAttributeValue(ax, "AXMinimized" as CFString, kCFBooleanFalse) }
        app.unhide()
        app.activate(options: [])
        AXUIElementSetAttributeValue(ax, "AXMain" as CFString, kCFBooleanTrue)
        AXUIElementPerformAction(ax, "AXRaise" as CFString)
    }
    func close() {
        if let btn = read(ax, "AXCloseButton") {
            AXUIElementPerformAction(btn as! AXUIElement, "AXPress" as CFString)
        }
    }
}
func windows(_ only: pid_t? = nil) -> [Tab] {
    guard AXIsProcessTrusted() else { return [] }
    let stack = Surface.visible()
    let ids = stack.map { $0.id }
    let exclude = pref.stringArray(forKey: "exclude") ?? []
    var result = [Tab]()
    for a in NSWorkspace.shared.runningApplications
    where (only == nil ? a.activationPolicy == .regular : a.processIdentifier == only)
        && a != NSRunningApplication.current && !exclude.contains(a.bundleIdentifier ?? "")
    {
        let e = AXUIElementCreateApplication(a.processIdentifier)
        AXUIElementSetMessagingTimeout(e, 0.15)
        for w in read(e, "AXWindows") as? [AXUIElement] ?? [] {
            guard read(w, "AXSubrole") as? String == "AXStandardWindow", let r = frameOf(w), r.width > 120,
                r.height > 70
            else { continue }
            let originalID = number(w)
            // Some OS versions may not export the optional AX window number.
            // A unique match in the same process is safe. Never guess a tie.
            guard let id = Surface.identify(originalID, pid: a.processIdentifier, frame: r, stack: stack),
                !result.contains(where: { $0.id == id })
            else { continue }
            let t = Tab(w, a, id: id)
            if !t.full { result.append(t) }
        }
    }
    return result.sorted { (ids.firstIndex(of: $0.id) ?? 999) < (ids.firstIndex(of: $1.id) ?? 999) }
}
final class Command: NSMenuItem {
    var run: () -> Void = {}
    init(_ title: String, _ action: @escaping () -> Void) {
        super.init(title: title, action: #selector(go), keyEquivalent: "")
        run = action; target = self
    }
    required init(coder: NSCoder) { fatalError() }
    @objc func go() { run() }
}
extension NSMenu {
    @discardableResult func item(_ text: String, _ checked: Bool = false, _ action: @escaping () -> Void)
        -> NSMenuItem
    {
        let i = Command(text, action); addItem(i); if checked { i.state = .on }; return i
    }
    func sub(_ text: String) -> NSMenu { let m = NSMenu(); item(text) {}.submenu = m; return m }
    func line() { addItem(.separator()) }
}
func prompt(_ title: String, _ current: String) -> String? {
    let a = NSAlert(); a.messageText = title
    let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 300, height: 26)); field.stringValue = current
    a.accessoryView = field; a.window.initialFirstResponder = field
    a.addButton(withTitle: L("确定", "OK")); a.addButton(withTitle: L("取消", "Cancel"))
    NSApp.activate(ignoringOtherApps: true)
    return a.runModal() == .alertFirstButtonReturn
        ? field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines) : nil
}
func panel() -> NSPanel {
    let p = NSPanel(
        contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    p.isOpaque = false; p.backgroundColor = .clear; p.hidesOnDeactivate = false
    p.hasShadow = true; p.collectionBehavior = [.transient, .ignoresCycle]; p.isReleasedWhenClosed = false
    return p
}
struct Saved: Codable {
    var name: String, color: Int, locked: Bool, rect: CGRect, tabs: [Record], index: Int, second: Int?,
        vertical: Bool, ratio: CGFloat
}
func parts(_ r: CGRect, _ vertical: Bool, _ ratio: CGFloat) -> [CGRect] {
    let n = round(((vertical ? r.height : r.width) - 6) * ratio)
    if vertical {
        return [
            CGRect(x: r.minX, y: r.maxY - n, width: r.width, height: n),
            CGRect(x: r.minX, y: r.minY, width: r.width, height: r.height - n - 6),
            CGRect(x: r.minX, y: r.maxY - n - 6, width: r.width, height: 6),
        ]
    }
    return [
        CGRect(x: r.minX, y: r.minY, width: n, height: r.height),
        CGRect(x: r.minX + n + 6, y: r.minY, width: r.width - n - 6, height: r.height),
        CGRect(x: r.minX + n, y: r.minY, width: 6, height: r.height),
    ]
}
var groups = [Group]()
func owner(_ t: Tab) -> Group? { groups.first { $0.tabs.contains(where: { $0.id == t.id }) } }
final class Divider: NSView {
    weak var group: Group?
    override func draw(_ dirtyRect: NSRect) {
        guard let group = group else { return }
        NSColor.separatorColor.withAlphaComponent(0.9).setFill()
        let scale = window?.backingScaleFactor ?? 2
        let thickness = max(1 / scale, 0.5)
        if group.vertical {
            NSRect(x: 0, y: (bounds.height - thickness) / 2, width: bounds.width, height: thickness).fill()
        } else {
            NSRect(x: (bounds.width - thickness) / 2, y: 0, width: thickness, height: bounds.height).fill()
        }
    }
    override func mouseDragged(with event: NSEvent) {
        guard let g = group else { return }
        let p = NSEvent.mouseLocation, r = g.rect
        g.ratio = min(0.75, max(0.25, g.vertical ? (r.maxY - p.y) / r.height : (p.x - r.minX) / r.width))
        g.layout()
    }
    override func resetCursorRects() {
        addCursorRect(bounds, cursor: group?.vertical == true ? .resizeUpDown : .resizeLeftRight)
    }
}

final class Group {
    var tabs: [Tab], active: Tab, second: Tab?, rect: CGRect
    var name = "", color = 0, locked = false, vertical = false, ratio: CGFloat = 0.5
    var zoomBack: CGRect?, pausedUntil = Date(), hidden = false, needsSync = false
    let bar = panel(), divider = panel(), view = Strip()
    let join = panel(), bridge = CornerJoin()
    var focusID: UInt32 = 0
    var focused: Tab { if let other = second, other.id == focusID { return other }; return active }
    var joinAnchor: UInt32 = 0
    var suspended = Set<UInt32>()
    var absentSince = [UInt32: TimeInterval]()
    var label: String { name.isEmpty ? tabs.map { $0.name }.joined(separator: " · ") : name }
    var saved: Saved {
        Saved(
            name: name, color: color, locked: locked, rect: rect, tabs: tabs.map { $0.record },
            index: tabs.firstIndex { $0 === active } ?? 0, second: tabs.firstIndex { $0 === second },
            vertical: vertical, ratio: ratio)
    }
    init(_ ts: [Tab], _ frame: CGRect) {
        tabs = ts; active = ts[0]; rect = fit(frame)
        // Keep overlays in the active Space and move them when the active window changes Space.
        for panel in [bar, join, divider] {
            panel.collectionBehavior.insert(.moveToActiveSpace)
            panel.ignoresMouseEvents = panel !== bar
        }
        bar.hasShadow = false
        view.group = self; bar.contentView = view
        join.hasShadow = false; join.ignoresMouseEvents = true
        bridge.group = self; join.contentView = bridge
        let d = Divider(); d.group = self; divider.contentView = d
        groups.append(self)
    }
    func position() {
        let b = CGRect(x: rect.minX, y: rect.maxY, width: rect.width, height: height)
        let changed = bar.frame.size != b.size
        if bar.frame.size == b.size && second == nil {
            if bar.frame.origin != b.origin { bar.setFrameOrigin(b.origin) }
        } else {
            bar.setFrame(b, display: true)
        }
        let lower = CGRect(x: b.minX, y: b.minY - 32, width: b.width, height: 32)
        if join.frame.size == lower.size {
            if join.frame.origin != lower.origin { join.setFrameOrigin(lower.origin) }
        } else {
            join.setFrame(lower, display: true)
        }
        if changed { view.reveal() }
        redraw()
        if second != nil {
            divider.setFrame(parts(rect, vertical, ratio)[2], display: true)
            divider.invalidateCursorRects(for: divider.contentView!)
        } else {
            divider.orderOut(nil)
        }
    }
    func redraw() {
        view.needsDisplay = true; bridge.needsDisplay = true
    }
    func show(_ id: UInt32) {
        hidden = false
        let ordered = second == nil ? [id] : visibleIDs().filter { $0 == active.id || $0 == second?.id }
        joinAnchor = ordered.last ?? id
        join.order(.below, relativeTo: Int(joinAnchor))
        bar.order(.above, relativeTo: Int(id))
        bar.ignoresMouseEvents = false
        if second != nil { divider.order(.above, relativeTo: Int(id)) }
    }
    func hide() {
        hidden = true
        for panel in [bar, join, divider] {
            panel.orderOut(nil)
            panel.setIsVisible(false)
        }
    }
    func follow(_ r: CGRect, except source: Tab? = nil) {
        guard r != rect else { return }
        let old = rect
        rect = r; needsSync = true
        if r.size == old.size && second == nil {
            bar.setFrameOrigin(CGPoint(x: r.minX, y: r.maxY))
            join.setFrameOrigin(CGPoint(x: r.minX, y: r.maxY - 32))
        } else {
            position()
        }
        let p = parts(r, vertical, ratio)
        for t in tabs where t !== source && !suspended.contains(t.id) && !t.app.isHidden {
            let dest = second == nil ? r : p[t === second ? 1 : 0]
            t.writer.push(dest, from: second == nil ? old.size : dest.size)
        }
    }
    func layout() {
        needsSync = false
        let p = parts(rect, vertical, ratio)
        for t in tabs where !t.app.isHidden && !suspended.contains(t.id) {
            t.place(second == nil ? rect : (t === second ? p[1] : p[0]))
        }
        position()
        pausedUntil = Date().addingTimeInterval(0.28)
    }
    func select(_ t: Tab) {
        guard tabs.contains(where: { $0 === t }) else { return }
        if second === t { second = active }
        active = t; focusID = t.id
        eventBadges.removeValue(forKey: t.name)
        badges.removeValue(forKey: t.name)
        suspended.remove(t.id)
        second?.raise(); active.raise()
        layout(); view.reveal(); show(t.id)
    }
    func zoom() {
        if let old = zoomBack {
            rect = fit(old); zoomBack = nil
        } else {
            zoomBack = rect; rect = fit(screenFor(rect).visibleFrame)
        }
        layout()
    }
    func dissolve() {
        for t in tabs { t.writer.settle() }
        if second != nil { second = nil; layout() }
        hide(); groups.removeAll { $0 === self }
    }
    func drop(_ t: Tab, _ point: CGPoint? = nil) {
        suspended.remove(t.id); absentSince[t.id] = nil
        tabs.removeAll { $0 === t }
        second = nil
        if let point = point {
            t.place(
                fit(
                    CGRect(
                        x: point.x - rect.width / 2, y: point.y - rect.height, width: rect.width,
                        height: rect.height)));
            t.raise()
        }
        if tabs.count < 2 {
            if let last = tabs.first, !suspended.contains(last.id) { last.place(rect) }; dissolve(); return
        }
        if t === active { active = tabs[0] }
        layout(); view.reveal()
    }
    func add(_ t: Tab) {
        guard !locked, owner(t) !== self, owner(t)?.locked != true else { return }
        owner(t)?.drop(t); tabs.append(t); select(t)
    }
    func sync(_ ids: [UInt32], _ slow: Bool) {
        guard Date() > pausedUntil, !view.dragging else { return }
        if slow {
            for t in tabs {
                var obj: CFTypeRef?
                let err = AXUIElementCopyAttributeValue(t.ax, "AXTitle" as CFString, &obj)
                if t.app.isTerminated || err == .invalidUIElement { drop(t); return }
                if let title = obj as? String, t.title != title { t.title = title; view.needsDisplay = true }
            }
        }
        // An absent window may also be minimized or hidden. Never discard a
        // group just because the user switched away from its desktop.
        let onScreen = Set(ids)
        let now = ProcessInfo.processInfo.systemUptime
        for t in tabs {
            if onScreen.contains(t.id) {
                absentSince[t.id] = nil
                if suspended.contains(t.id) && !t.full {
                    suspended.remove(t.id)
                    if t !== active && !hidden { t.place(rect) }
                }
            } else {
                suspended.insert(t.id)
            }
        }
        if slow {
            let hasPeer = tabs.contains { onScreen.contains($0.id) && !$0.full }
            for t in tabs {
                if t.full {
                    suspended.insert(t.id)
                    if pref.bool(forKey: "detachFull") { drop(t); return }
                } else if !onScreen.contains(t.id) && hasPeer && !t.app.isHidden && !t.minimized && !hidden
                    && !active.minimized && pref.bool(forKey: "detachSpace")
                {
                    if now - (absentSince[t.id] ?? now) > 1.2 { drop(t); return }
                    if absentSince[t.id] == nil { absentSince[t.id] = now }
                } else {
                    absentSince[t.id] = nil
                }
            }
        }
        let visible = ids.compactMap { id in tabs.first { $0.id == id } }
        guard let top = visible.first else { if !hidden { hide() }; return }
        if focusID != top.id { focusID = top.id; view.reveal() }
        if top.full { if !hidden { hide() }; return }
        if hidden && top === active { layout() }
        if top !== active && top !== second {
            if active.minimized && !hidden {
                for t in tabs where t !== active {
                    AXUIElementSetAttributeValue(t.ax, "AXMinimized" as CFString, kCFBooleanTrue)
                }
                hide(); return
            }
            active = top; view.reveal(); layout()
        }
        if let r = top.frame {
            if second == nil && rect != r {
                if NSEvent.pressedMouseButtons & 1 == 0 { rect = fit(r); layout() } else { follow(r, except: top) }
            } else if second != nil && slow && NSEvent.pressedMouseButtons == 0 {
                let expected = parts(rect, vertical, ratio)[top === second ? 1 : 0]
                if r != expected { layout() }
            }
        }
        if needsSync && NSEvent.pressedMouseButtons == 0 { needsSync = false; layout() }
        if hidden || !bar.isVisible || slow || (second == nil && joinAnchor != top.id) { show(top.id) }
    }
}
func makeGroup(_ ts: [Tab]) {
    let free = ts.filter { owner($0) == nil }
    guard free.count > 1, let r = free[0].frame else { return }
    let g = Group(free, r); g.select(free[0])
}
func pickColor(_ menu: NSMenu, _ selected: Int, _ apply: @escaping (Int) -> Void) {
    for i in colors.indices { menu.item(colorNames[i], i == selected) { apply(i) } }
}
func candidates(_ menu: NSMenu, _ ts: [Tab], _ choose: @escaping (Tab) -> Void) {
    if ts.isEmpty {
        menu.addItem(withTitle: L("没有可用窗口", "No available windows"), action: nil, keyEquivalent: ""); return
    }
    for t in ts {
        let item = menu.item(String((t.name + "  ·  " + t.label).prefix(72))) { choose(t) }
        let icon = t.app.icon?.copy() as? NSImage; icon?.size = NSSize(width: 16, height: 16); item.image = icon
    }
}
extension Group {
    func menu(_ tab: Tab?) -> NSMenu {
        let m = NSMenu()
        if let t = tab {
            m.item(L("重命名标签…", "Rename Tab…")) {
                if let s = prompt(L("标签名（留空恢复）", "Tab name (blank resets)"), t.alias) {
                    t.alias = s; self.view.needsDisplay = true
                }
            }
            pickColor(m.sub(L("标签颜色", "Tab Color")), t.color) {
                t.color = $0; self.view.needsDisplay = true
            }
            pickColor(m.sub(L("为此应用自动配色", "Default App Color")), t.color) { i in
                var rules = pref.dictionary(forKey: "rules") ?? [:]; rules[t.bundle] = i;
                pref.set(rules, forKey: "rules")
                for g in groups {
                    for x in g.tabs where x.bundle == t.bundle { x.color = i }; g.view.needsDisplay = true
                }
            }
            if !locked {
                m.item(L("移出分组", "Detach Tab")) {
                    self.drop(t, CGPoint(x: self.rect.midX + 40, y: self.rect.maxY - 44))
                }
                m.item(L("关闭此窗口", "Close This Window")) { t.close() }
            }
            m.line()
        }
        m.item(L("重命名分组…", "Rename Group…")) {
            if let s = prompt(L("分组名", "Group name"), self.name) { self.name = s; self.view.needsDisplay = true }
        }
        pickColor(m.sub(L("分组颜色", "Group Color")), color) {
            self.color = $0; self.redraw()
        }
        m.item(L("保存分组", "Save Group")) { savePreset(self) }
        m.item(L("锁定分组", "Lock Group"), locked) {
            self.locked.toggle(); self.view.needsDisplay = true
        }
        m.item(L("最大化 / 还原", "Maximize / Restore")) { self.zoom() }
        m.item(L("最小化分组", "Minimize Group")) {
            for x in self.tabs { AXUIElementSetAttributeValue(x.ax, "AXMinimized" as CFString, kCFBooleanTrue) }
            self.hide()
        }
        if NSScreen.screens.count > 1 {
            let screens = m.sub(L("移到显示器", "Move to Display"))
            for s in NSScreen.screens {
                screens.item(s.localizedName) {
                    self.rect = fit(CGRect(origin: s.visibleFrame.origin, size: self.rect.size), s); self.layout()
                }
            }
        }
        if !locked {
            let others = groups.filter { $0 !== self && !$0.locked }
            if !others.isEmpty {
                let merge = m.sub(L("合并分组", "Merge Group"))
                for o in others {
                    merge.item(o.label) {
                        o.dissolve(); self.tabs += o.tabs; self.layout()
                    }
                }
            }
            m.line()
            m.item(L("解散分组，保留窗口", "Dissolve Group, Keep Windows")) { self.dissolve() }
            m.item(L("关闭组内全部窗口…", "Close All Windows…")) {
                let a = NSAlert(); a.messageText = L("请求关闭组内所有窗口？", "Close all windows in the group?")
                a.addButton(withTitle: L("取消", "Cancel")); a.addButton(withTitle: L("关闭全部", "Close All"))
                if a.runModal() == .alertSecondButtonReturn { self.tabs.forEach { $0.close() } }
            }
        }
        return m
    }
    func splitMenu() -> NSMenu {
        let m = NSMenu()
        if second != nil {
            m.item(L("退出分屏", "Exit Split View")) {
                self.second = nil; self.select(self.active)
            }
        }
        let axis = pref.integer(forKey: "splitAxis")
        for v in [false, true] where axis == 0 || (axis == 2) == v {
            let sub = axis == 0 ? m.sub(v ? L("上下分屏", "Top and Bottom") : L("左右分屏", "Side by Side")) : m
            candidates(sub, tabs.filter { $0 !== active }) { t in
                self.second = t; self.vertical = v; self.select(self.active)
            }
        }
        return m
    }
}

// The strip has a flat bottom. Its noninteractive continuation sits *behind*
// the native window so AppKit's actual corner mask defines the join.
func shellColor(_ g: Group, _ dark: Bool) -> NSColor {
    let base = NSColor(white: dark ? 0.115 : 0.895, alpha: 1)
    let tint = g.color == 0 ? base : (base.blended(withFraction: 0.20, of: colors[g.color]) ?? base)
    return tint.withAlphaComponent(pref.double(forKey: "opacity"))
}
final class CornerJoin: NSView {
    weak var group: Group?
    override func draw(_ dirtyRect: NSRect) {
        guard let g = group else { return }
        let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        shellColor(g, dark).setFill()
        // Only the two outer edges (and split-view corners) need a backing.
        let w = min(bounds.width / 2, 32)
        NSRect(x: 0, y: 0, width: w, height: bounds.height).fill()
        NSRect(x: bounds.maxX - w, y: 0, width: w, height: bounds.height).fill()
        if g.second != nil && !g.vertical {
            let x = parts(g.rect, false, g.ratio)[2].midX - g.rect.minX
            NSRect(x: x - w, y: 0, width: 2 * w, height: bounds.height).fill()
        }
    }
}
struct StripLayout {
    var tiles = [CGRect]()
    var buttons = [CGRect]()
    var offset = 0
    var lastOffset = 0
    init(width: CGFloat, h: CGFloat, desired: [CGFloat], offset: Int, buttonsAtEnd: Bool) {
        guard !desired.isEmpty else { return }
        let pad: CGFloat = 6, gap: CGFloat = 2
        let button = min(max(24, h - 2), max(12, (width - 62) / 3))
        let room = max(1, width - 2 * pad - button * 3 - 4)
        let capacity = max(1, min(desired.count, Int((room + gap) / (82 + gap))))
        lastOffset = desired.count - capacity
        self.offset = max(0, min(offset, lastOffset))
        let shown = desired[self.offset..<(self.offset + capacity)]
        var space = room - gap * CGFloat(capacity - 1), cap = space
        // Reserve the natural widths of short titles, then share only scarce space.
        for (i, n) in shown.sorted().enumerated() {
            cap = space / CGFloat(capacity - i)
            if n >= cap { break }
            space -= n
        }
        var x = pad
        for n in shown {
            let w = min(n, cap)
            tiles.append(CGRect(x: x, y: 1, width: w, height: h - 2))
            x += w + gap
        }
        if buttonsAtEnd { x = width - pad - 3 * button }
        for _ in 0..<3 {
            buttons.append(CGRect(x: x, y: 0, width: button, height: h))
            x += button
        }
    }
    func tab(_ x: CGFloat) -> Int? {
        tiles.firstIndex(where: { $0.minX - 1 <= x && x < $0.maxX + 1 }).map { offset + $0 }
    }
    func button(_ x: CGFloat) -> Int? {
        buttons.firstIndex(where: { $0.minX <= x && x < $0.maxX })
    }
}
final class Strip: NSView {
    weak var group: Group?
    var start = CGPoint.zero, original = CGRect.zero, pressed: Tab?, dragging = false, offset = 0
    var hoverX: CGFloat = -1
    var area: NSTrackingArea?
    var movingGroup = false
    var dropTimer: Timer?
    weak var dropTab: Tab?
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        registerForDraggedTypes([
            .fileURL, .URL, .string, .tiff, .png, .rtf, .html, .pdf,
            NSPasteboard.PasteboardType("public.data"),
        ])
    }
    func contentDrag(_ info: NSDraggingInfo) -> Bool {
        !(info.draggingPasteboard.types ?? []).isEmpty
    }
    func cancelFileDrag() {
        dropTimer?.invalidate(); dropTimer = nil; dropTab = nil
    }
    func hoverFile(_ info: NSDraggingInfo) {
        guard let g = group, contentDrag(info) else { return }
        let p = convert(info.draggingLocation, from: nil)
        guard let i = index(p.x), g.tabs.indices.contains(i), g.tabs[i] !== g.focused else {
            cancelFileDrag(); return
        }
        let t = g.tabs[i]
        guard dropTab !== t else { return }
        dropTimer?.invalidate(); dropTab = t
        dropTimer = Timer.scheduledTimer(withTimeInterval: 0.35, repeats: false) { [weak self, weak g, weak t] _ in
            guard let self, let g, let t, self.dropTab === t else { return }
            g.select(t)
            self.dropTimer = nil
        }
    }
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        hoverFile(sender); return contentDrag(sender) ? .copy : []
    }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        hoverFile(sender); return contentDrag(sender) ? .copy : []
    }
    override func draggingExited(_ sender: NSDraggingInfo?) { cancelFileDrag() }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        cancelFileDrag(); return false
    }
    var count: Int { group?.tabs.count ?? 1 }
    var font: NSFont {
        .systemFont(
            ofSize: max(11, min(14, 11.5 + (height - 26) / 7)), weight: pref.bool(forKey: "bold") ? .bold : .medium
        )
    }
    var iconSize: CGFloat { min(19, round(height * 0.50)) }
    func label(_ t: Tab) -> String { t.label.replacingOccurrences(of: "\n", with: " ") }
    var geometry: StripLayout {
        let f = font
        let size = iconSize, limit = CGFloat(pref.integer(forKey: "maxWidth"))
        let widths =
            group?.tabs.map { t -> CGFloat in
                let badge = badges[t.name] == nil ? 0 : CGFloat(40)
                let text = (label(t) as NSString).size(withAttributes: [.font: f]).width
                return min(limit, max(82, ceil(text) + size + 43 + badge))
            } ?? []
        return StripLayout(
            width: bounds.width, h: height, desired: widths, offset: offset,
            buttonsAtEnd: pref.bool(forKey: "buttonsAtEnd"))
    }
    var slots: Int { geometry.tiles.count }
    func reveal() {
        guard let g = group, let i = g.tabs.firstIndex(where: { $0 === g.focused }) else { return }
        let layout = geometry
        offset = max(0, min(layout.lastOffset, min(i, max(offset, i - layout.tiles.count + 1))))
        needsDisplay = true
    }
    func index(_ x: CGFloat) -> Int? { geometry.tab(x) }
    func buttonIndex(_ x: CGFloat) -> Int? { geometry.button(x) }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let area = area { removeTrackingArea(area) }
        let a = NSTrackingArea(
            rect: .zero, options: [.inVisibleRect, .activeAlways, .mouseEnteredAndExited, .mouseMoved],
            owner: self, userInfo: nil)
        area = a; addTrackingArea(a)
    }
    override func mouseEntered(with event: NSEvent) { mouseMoved(with: event) }
    override func mouseMoved(with event: NSEvent) {
        let x = event.locationInWindow.x
        let layout = geometry
        if layout.tab(x) != layout.tab(hoverX) || layout.button(x) != layout.button(hoverX) {
            if let i = layout.tab(x), let g = group {
                toolTip = g.tabs[i].label
            } else if let j = layout.button(x) {
                toolTip = [L("分屏浏览", "Split View"), L("所有标签页", "All Tabs"), L("添加窗口", "Add Window")][j]
            } else {
                toolTip = group?.label
            }
            needsDisplay = true
        }
        hoverX = x
    }
    override func mouseExited(with event: NSEvent) { hoverX = -1; needsDisplay = true }
    func symbol(_ key: String, _ box: CGRect, _ tint: NSColor) {
        guard let image = NSImage(systemSymbolName: key, accessibilityDescription: nil) else { return }
        let size = image.size, scale = min(box.width / size.width, box.height / size.height)
        let w = round(size.width * scale), h = round(size.height * scale)
        let target = CGRect(x: round(box.midX - w / 2), y: round(box.midY - h / 2), width: w, height: h)
        let context = NSGraphicsContext.current?.cgContext
        context?.beginTransparencyLayer(auxiliaryInfo: nil)
        image.draw(in: target)
        tint.setFill(); target.fill(using: .sourceIn)
        context?.endTransparencyLayer()
    }
    func ejectBox(_ tile: CGRect) -> CGRect {
        CGRect(x: tile.maxX - 20, y: round(tile.midY - 6), width: 12, height: 12)
    }
    override func draw(_ dirtyRect: NSRect) {
        guard let g = group else { return }
        let layout = geometry
        offset = layout.offset
        let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let opacity = CGFloat(pref.double(forKey: "opacity"))
        let r = min(15, height * 0.52)
        let back = NSBezierPath(
            roundedRect: bounds.insetBy(dx: 0, dy: -r / 2).offsetBy(dx: 0, dy: -r / 2), xRadius: r, yRadius: r)
        shellColor(g, dark).setFill(); back.fill()
        let size = iconSize
        let style = NSMutableParagraphStyle(); style.lineBreakMode = .byTruncatingTail
        let f = font
        let textHeight = ceil(f.ascender - f.descender + f.leading)
        for (j, tile) in layout.tiles.enumerated() {
            let t = g.tabs[offset + j], selected = t === g.focused
            let otherHalf = (t === g.second || t === g.active) && !selected
            let hover = tile.contains(CGPoint(x: hoverX, y: height / 2))
            let tone = t.color == 0 ? g.color : t.color
            let c = colors[tone]
            let bg = NSColor(
                white: selected
                    ? (dark ? 0.405 : 0.225) : (dark ? (hover ? 0.245 : 0.17) : (hover ? 0.995 : 0.945)), alpha: 1)
            let ink = selected ? NSColor.white : NSColor(white: dark ? 0.81 : 0.18, alpha: 1)
            let base = tone == 0 ? bg : (bg.blended(withFraction: selected ? 0.18 : 0.12, of: c) ?? bg)
            let shape = NSBezierPath(roundedRect: tile, xRadius: 7, yRadius: 7)
            base.withAlphaComponent(opacity).setFill(); shape.fill()
            if otherHalf || tone != 0 {
                c.withAlphaComponent(opacity).setFill()
                NSBezierPath(
                    roundedRect: CGRect(x: tile.minX + 9, y: tile.minY, width: max(0, tile.width - 18), height: 2),
                    xRadius: 1, yRadius: 1
                ).fill()
            }
            if tile.width < 24 { continue }
            let icon = CGRect(x: tile.minX + 7, y: round(tile.midY - size / 2), width: size, height: size)
            t.app.icon?.draw(in: icon)
            var right = tile.maxX - 6
            if tile.width >= 74 {
                let box = ejectBox(tile)
                symbol(
                    g.locked ? "lock.fill" : "arrow.up.right.square", box, ink.withAlphaComponent(hover ? 1 : 0.80)
                )
                right = box.minX - 6
            }
            if let badge = badges[t.name], tile.width > 110 {
                let bf = NSFont.systemFont(ofSize: 10, weight: .bold)
                let w = max(16, min(46, (badge as NSString).size(withAttributes: [.font: bf]).width + 8))
                let b = CGRect(x: right - w, y: round(tile.midY - 8), width: w, height: 16)
                colors[pref.integer(forKey: "badgeColor")].setFill()
                NSBezierPath(roundedRect: b, xRadius: 8, yRadius: 8).fill()
                (badge as NSString).draw(
                    in: b.insetBy(dx: 3, dy: 1.5),
                    withAttributes: [.font: bf, .foregroundColor: NSColor.white, .paragraphStyle: style])
                right = b.minX - 4
            }
            let textBox = CGRect(
                x: icon.maxX + 5, y: round(tile.midY - textHeight / 2), width: max(0, right - icon.maxX - 5),
                height: textHeight + 1)
            let shadow = NSShadow()
            shadow.shadowColor =
                ink == NSColor.white || dark
                ? NSColor.black.withAlphaComponent(0.8) : NSColor.white.withAlphaComponent(0.85)
            shadow.shadowBlurRadius = 2
            var attrs: [NSAttributedString.Key: Any] = [.font: f, .paragraphStyle: style, .foregroundColor: ink]
            if opacity < 0.6 { attrs[.shadow] = shadow }
            (label(t) as NSString).draw(in: textBox, withAttributes: attrs)
            if selected && opacity < 0.5 {
                NSColor.labelColor.withAlphaComponent(0.8).setFill()
                NSBezierPath(
                    roundedRect: CGRect(x: tile.minX + 8, y: 1, width: max(0, tile.width - 16), height: 1.5),
                    xRadius: 1, yRadius: 1
                ).fill()
            }
        }
        for (i, key) in ["rectangle.split.2x1", "square.stack", "plus"].enumerated() {
            let b = layout.buttons[i]
            if layout.button(hoverX) == i {
                NSColor.labelColor.withAlphaComponent(0.12).setFill()
                NSBezierPath(roundedRect: b.insetBy(dx: 1, dy: 3), xRadius: 5, yRadius: 5).fill()
            }
            let edge = min(b.width - 2, min(16, height / 2))
            symbol(
                key, CGRect(x: b.midX - edge / 2, y: b.midY - edge / 2, width: edge, height: edge),
                NSColor.labelColor.withAlphaComponent(0.85))
        }
    }
    override func scrollWheel(with event: NSEvent) {
        offset = min(
            max(0, count - slots), max(0, offset + (event.scrollingDeltaY + event.scrollingDeltaX < 0 ? 1 : -1)));
        needsDisplay = true
    }
    override func rightMouseDown(with event: NSEvent) {
        guard let g = group else { return }
        NSMenu.popUpContextMenu(g.menu(index(event.locationInWindow.x).map { g.tabs[$0] }), with: event, for: self)
    }
    override func otherMouseDown(with event: NSEvent) {
        if event.buttonNumber == 2, let g = group, !g.locked, let i = index(event.locationInWindow.x) {
            g.tabs[i].close()
        }
    }
    override func mouseDown(with event: NSEvent) {
        guard let g = group else { return }
        let x = event.locationInWindow.x
        pressed = nil; dragging = false; movingGroup = false
        if let i = index(x) {
            let tile = geometry.tiles[i - geometry.offset]
            if !g.locked, tile.width >= 74, ejectBox(tile).insetBy(dx: -3, dy: -3).contains(event.locationInWindow)
            {
                g.drop(g.tabs[i], CGPoint(x: g.rect.midX + 40, y: g.rect.maxY - 44)); return
            }
            start = NSEvent.mouseLocation; original = g.rect; pressed = g.tabs[i]
            if event.clickCount == 2 { g.zoom(); pressed = nil }
            return
        }
        let m = NSMenu()
        guard let button = buttonIndex(x) else {
            if event.clickCount == 2 { g.zoom(); return }
            movingGroup = true; start = NSEvent.mouseLocation; original = g.rect; return
        }
        if button == 2 {
            if g.locked { return }
            candidates(m, windows().filter { owner($0) == nil }) { g.add($0) }
        } else if button == 0 {
            NSMenu.popUpContextMenu(g.splitMenu(), with: event, for: self); return
        } else {
            candidates(m, g.tabs) { g.select($0) }
            m.line(); m.item(L("分组管理", "Manage Group")) {}.submenu = g.menu(nil)
        }
        NSMenu.popUpContextMenu(m, with: event, for: self)
    }
    override func mouseDragged(with event: NSEvent) {
        guard let g = group, movingGroup || pressed != nil else { return }
        let p = NSEvent.mouseLocation, dx = p.x - start.x, dy = p.y - start.y
        if hypot(dx, dy) > 5 { dragging = true }
        if dragging && (movingGroup || g.locked || event.modifierFlags.contains(.option)) {
            movingGroup = true; g.follow(fit(original.offsetBy(dx: dx, dy: dy)))
        }
    }
    override func mouseUp(with event: NSEvent) {
        defer { pressed = nil; dragging = false; movingGroup = false }
        guard let g = group else { return }
        if movingGroup { if dragging { g.layout() }; return }
        guard let t = pressed else { return }
        if !dragging { g.select(t); return }
        guard !g.locked, !event.modifierFlags.contains(.option) else { return }
        let p = NSEvent.mouseLocation
        if let dest = groups.first(where: { $0 !== g && $0.bar.isVisible && $0.bar.frame.contains(p) }) {
            dest.add(t)
        } else if g.bar.frame.insetBy(dx: 0, dy: -10).contains(p), let i = index(event.locationInWindow.x) {
            g.tabs.removeAll { $0 === t }; g.tabs.insert(t, at: min(i, g.tabs.count)); needsDisplay = true
        } else if g.bar.frame.contains(p) {
            g.tabs.removeAll { $0 === t }; g.tabs.append(t); g.view.reveal()
        } else {
            g.drop(t, p)
        }
    }
}

func savedList(_ key: String) -> [Saved] {
    guard let data = pref.data(forKey: key) else { return [] }
    return (try? JSONDecoder().decode([Saved].self, from: data)) ?? []
}
func storeList(_ list: [Saved], _ key: String) {
    if let data = try? JSONEncoder().encode(list), data != pref.data(forKey: key) { pref.set(data, forKey: key) }
}
func savePreset(_ g: Group) {
    guard let name = prompt(L("保存为", "Save as"), g.label), !name.isEmpty else { return }
    var list = savedList("presets").filter { $0.name != name }
    var s = g.saved; s.name = name; list.append(s); storeList(list, "presets")
}
func restore(_ list: [Saved], _ notify: Bool = false) {
    guard !list.isEmpty else { return }
    var pool = windows().filter { owner($0) == nil }
    var missed = 0
    for s in list {
        var matched = [Int: Tab]()
        for (i, r) in s.tabs.enumerated() {
            let choices = pool.indices.filter { pool[$0].bundle == r.bundle }
            guard
                let j = choices.first(where: { pool[$0].title == r.title })
                    ?? (choices.count == 1 && s.tabs.filter { $0.bundle == r.bundle }.count == 1
                        ? choices.first : nil)
            else { missed += 1; continue }
            let t = pool.remove(at: j); t.alias = r.alias; t.color = r.color; matched[i] = t
        }
        let tabs = s.tabs.indices.compactMap { matched[$0] }
        if tabs.count < 2 { continue }
        let g = Group(tabs, s.rect); g.name = s.name; g.color = s.color; g.locked = s.locked;
        g.vertical = s.vertical; g.ratio = s.ratio
        g.active = matched[s.index] ?? tabs[0]; g.second = s.second.flatMap { matched[$0] }
        if g.second === g.active { g.second = nil }
        g.select(g.active)
    }
    if notify && missed > 0 {
        let a = NSAlert();
        a.messageText = L("有窗口未匹配，请先打开对应窗口。", "Some windows were unavailable. Open them first."); a.runModal()
    }
}
// WindowServer keeps updating during native and custom title-bar drags. AX may
// report the dragged window's original frame, block, or hit a renderer process.
// Keep the preview entirely geometry-based, then validate both handles on drop.
struct Surface {
    let id: CGWindowID
    let pid: pid_t
    let frame: CGRect
    static func visible() -> [Surface] {
        let info =
            CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], 0) as? [[String: Any]] ?? []
        let primary = ceilingY
        return info.compactMap { row in
            guard (row["kCGWindowLayer"] as? Int) == 0,
                let pid = row["kCGWindowOwnerPID"] as? pid_t, pid != getpid(),
                let id = row["kCGWindowNumber"] as? UInt32, id != 0,
                (row["kCGWindowAlpha"] as? Double ?? 1) > 0,
                let bounds = row["kCGWindowBounds"] as? [String: Any],
                let r = CGRect(dictionaryRepresentation: bounds as CFDictionary),
                r.width > 120, r.height > 70
            else { return nil }
            return Surface(
                id: id, pid: pid, frame: CGRect(x: r.minX, y: primary - r.maxY, width: r.width, height: r.height))
        }
    }
    static func identify(_ id: CGWindowID, pid: pid_t, frame: CGRect, stack: [Surface]) -> CGWindowID? {
        if id != 0 { return stack.first { $0.id == id && $0.pid == pid }?.id }
        let matches = stack.filter {
            $0.pid == pid && abs($0.frame.minX - frame.minX) < 1 && abs($0.frame.minY - frame.minY) < 1
                && abs($0.frame.width - frame.width) < 1 && abs($0.frame.height - frame.height) < 1
        }
        return matches.count == 1 ? matches.first?.id : nil
    }
    func matches(_ t: Tab) -> Bool { id == t.id && pid == t.app.processIdentifier }
    func resolve() -> Tab? {
        if let grouped = groups.lazy.flatMap({ $0.tabs }).first(where: matches) { return grouped }
        return windows(pid).first(where: matches)
    }
}

struct DragPath {
    let start: CGPoint
    let originals: [CGWindowID: Surface]
    private(set) var movingID: CGWindowID?

    init(_ point: CGPoint, _ stack: [Surface]) {
        start = point
        originals = Dictionary(
            stack.filter { $0.frame.insetBy(dx: -2, dy: -2).contains(point) }.map { ($0.id, $0) },
            uniquingKeysWith: { first, _ in first })
    }
    mutating func moved(at point: CGPoint, stack: [Surface]) -> Surface? {
        guard hypot(point.x - start.x, point.y - start.y) > 5 else { return nil }
        for w in stack {
            guard movingID == nil || w.id == movingID, let first = originals[w.id], first.pid == w.pid else {
                continue
            }
            let dx = w.frame.minX - first.frame.minX
            let dy = w.frame.maxY - first.frame.maxY
            guard hypot(dx, dy) > 2, w.frame.insetBy(dx: -24, dy: -24).contains(point) else { continue }
            // Resizing an edge or selecting text must never group windows.
            let resizing =
                abs(w.frame.width - first.frame.width) > 2 || abs(w.frame.height - first.frame.height) > 2
            if movingID == nil && resizing
                && (abs(w.frame.maxX - first.frame.maxX) < 2 || abs(w.frame.minY - first.frame.minY) < 2)
            {
                continue
            }
            movingID = w.id
            return w
        }
        return nil
    }
}

final class MergePreview: NSView {
    override func draw(_ dirtyRect: NSRect) {
        let border = NSBezierPath(roundedRect: bounds.insetBy(dx: 2, dy: 2), xRadius: 14, yRadius: 14)
        NSColor.systemBlue.withAlphaComponent(0.20).setFill()
        border.fill()
        NSColor.systemBlue.setStroke()
        border.lineWidth = 3
        border.stroke()
        let message = L("松开鼠标合并窗口", "Release to group windows") as NSString
        let style: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 14, weight: .semibold), .foregroundColor: NSColor.white,
        ]
        let size = message.size(withAttributes: style)
        guard bounds.width > size.width + 40 else { return }
        let label = CGRect(
            x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2, width: size.width,
            height: size.height
        ).integral
        NSColor.systemBlue.setFill()
        NSBezierPath(roundedRect: label.insetBy(dx: -14, dy: -9), xRadius: 12, yRadius: 12).fill()
        message.draw(in: label, withAttributes: style)
    }
}

final class Drag {
    var down = false
    private var path: DragPath?
    private var source: Surface?
    private(set) var target: Surface?
    private var eligible = Set<pid_t>()
    private var readiness = HoverClock()
    private var generation = 0
    private(set) var ready = false
    private(set) var fastTimer: Timer?
    let overlay = panel()
    var modifierHeld: Bool {
        let flags = NSEvent.ModifierFlags(rawValue: UInt(CGEventSource.flagsState(.combinedSessionState).rawValue))
        return dragModifierHeld(flags) || dragModifierHeld(NSEvent.modifierFlags)
    }
    init() {
        overlay.ignoresMouseEvents = true
        overlay.level = .floating
        overlay.contentView = MergePreview()
        overlay.hasShadow = false
    }
    private func clearTarget() {
        if ready { overlay.orderOut(nil) }
        target = nil; readiness = HoverClock(); ready = false
    }
    func reset() {
        generation += 1
        fastTimer?.invalidate(); fastTimer = nil
        down = false; source = nil; path = nil; eligible.removeAll(); clearTarget()
    }
    func begin(at p: CGPoint, stack: [Surface]) {
        reset()
        down = true
        // A bar from another group may be behind the frontmost title bar.
        // Only actual movement of an ungrouped source can arm a preview.
        let dragPath = DragPath(p, stack)
        if !dragPath.originals.isEmpty { path = dragPath }
    }
    private func startTimer() {
        guard fastTimer == nil, path != nil else { return }
        let t = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in self?.poll() }
        fastTimer = t
        RunLoop.main.add(t, forMode: .common)
    }
    private func allowedApps() -> Set<pid_t> {
        let excluded = Set(pref.stringArray(forKey: "exclude") ?? [])
        return Set(
            NSWorkspace.shared.runningApplications.compactMap { app -> pid_t? in
                guard app.activationPolicy == .regular, app != .current,
                    !excluded.contains(app.bundleIdentifier ?? "")
                else { return nil }
                return app.processIdentifier
            })
    }
    private func destination(_ stack: [Surface], at p: CGPoint, excluding moving: Surface) -> Surface? {
        let hit = stack.firstIndex { $0.id != moving.id && $0.frame.contains(p) }
        // A bar can sit behind another app. Prefer the uncovered window under the pointer.
        for g in groups where g.bar.isVisible && g.bar.frame.contains(p) {
            guard let index = stack.firstIndex(where: { $0.matches(g.active) && $0.id != moving.id }),
                index <= (hit ?? stack.count)
            else { continue }
            return g.locked ? nil : stack[index]
        }
        guard let hit = hit else { return nil }
        let window = stack[hit]
        guard eligible.contains(window.pid),
            !groups.contains(where: { g in g.locked && g.tabs.contains(where: window.matches) })
        else { return nil }
        return window
    }
    func track(at p: CGPoint, stack: [Surface], now: TimeInterval, modifier: Bool) {
        guard down else { return }
        guard modifier, let moved = path?.moved(at: p, stack: stack) else { clearTarget(); return }
        if source == nil {
            eligible = allowedApps()
            guard eligible.contains(moved.pid), !groups.contains(where: { $0.tabs.contains(where: moved.matches) })
            else {
                path = nil; clearTarget(); return
            }
        }
        source = moved
        guard let t = destination(stack, at: p, excluding: moved) else { clearTarget(); return }
        if t.id != target?.id { clearTarget() }
        target = t
        if readiness.update(id: t.id, now: now, delay: pref.double(forKey: "delay")) {
            if overlay.frame != t.frame { overlay.setFrame(t.frame, display: true) }
            if !ready { overlay.orderFrontRegardless(); ready = true }
        }
    }
    func end(at p: CGPoint, stack: [Surface]) {
        let moving = source, chosen = target
        let valid = ready && moving.map { destination(stack, at: p, excluding: $0)?.id == chosen?.id } == true
        reset()
        guard valid, let moving = moving, let chosen = chosen,
            stack.contains(where: { $0.id == moving.id && $0.pid == moving.pid })
        else { return }
        complete(moving, chosen, attempt: 0, gesture: generation)
    }
    private func complete(_ moving: Surface, _ chosen: Surface, attempt: Int, gesture: Int) {
        guard gesture == generation, AXIsProcessTrusted(), moving.id != chosen.id else { return }
        guard let s = moving.resolve(), let t = chosen.resolve(), let frame = t.frame else {
            // Some applications don't return AXWindows until after mouse-up.
            if attempt < 3 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in
                    self?.complete(moving, chosen, attempt: attempt + 1, gesture: gesture)
                }
            }
            return
        }
        guard owner(s) == nil, !s.full, !t.full, !s.minimized, !t.minimized,
            !s.app.isHidden, !t.app.isHidden
        else { return }
        if let group = owner(t) { group.add(s) } else { let group = Group([t, s], frame); group.select(s) }
    }
    func mouseDown(_ event: NSEvent) {
        if !down {
            let p =
                event.cgEvent.map { CGPoint(x: $0.location.x, y: ceilingY - $0.location.y) }
                ?? NSEvent.mouseLocation
            begin(at: p, stack: Surface.visible())
        }
        if dragModifierHeld(event.modifierFlags) || modifierHeld { startTimer() }
    }
    func poll() {
        let p = NSEvent.mouseLocation
        let pressed = NSEvent.pressedMouseButtons & 1 != 0
        if !pressed {
            if down {
                if ready { end(at: p, stack: Surface.visible()) } else { reset() }
            }
            return
        }
        if !down { begin(at: p, stack: Surface.visible()) }
        guard path != nil else { return }
        if !modifierHeld {
            clearTarget(); fastTimer?.invalidate(); fastTimer = nil
            return
        }
        startTimer()
        track(at: p, stack: Surface.visible(), now: ProcessInfo.processInfo.systemUptime, modifier: true)
    }
}
struct HoverClock {
    var started: TimeInterval = 0
    var current: UInt32?
    mutating func update(id: UInt32, now: TimeInterval, delay: TimeInterval) -> Bool {
        if id != current { current = id; started = now }
        return now >= started + delay
    }
}
func dragModifierHeld(_ flags: NSEvent.ModifierFlags) -> Bool {
    let modifiers: [NSEvent.ModifierFlags] = [.shift, .control, .option]
    let index = pref.integer(forKey: "modifier")
    return flags.contains(modifiers.indices.contains(index) ? modifiers[index] : .shift)
}
func applyStyle() {
    let key = pref.string(forKey: "appearance") ?? ""
    NSApp.appearance = key.isEmpty ? nil : NSAppearance(named: NSAppearance.Name(key))
    for g in groups { g.rect = fit(g.rect); g.layout() }
}
var badges = [String: String]()
var eventBadges = [String: String]()
final class BadgeWatcher {
    private var observers = [pid_t: AXObserver]()
    private var registered = Set<UInt32>()
    private lazy var refcon = Unmanaged.passUnretained(self).toOpaque()
    deinit { for observer in observers.values { CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes) } }
    private static let callback: AXObserverCallback = { _, element, notification, refcon in
        guard let refcon else { return }
        Unmanaged<BadgeWatcher>.fromOpaque(refcon).takeUnretainedValue().changed(element, notification as String)
    }
    func refresh() {
        for t in groups.flatMap({ $0.tabs }) where !registered.contains(t.id) {
            observe(t)
        }
    }
    private func observe(_ t: Tab) {
        guard let observer = observer(for: t.app.processIdentifier) else { return }
        let result1 = AXObserverAddNotification(observer, t.ax, kAXTitleChangedNotification as CFString, refcon)
        let result2 = AXObserverAddNotification(observer, t.ax, kAXValueChangedNotification as CFString, refcon)
        if result1 == .success || result2 == .success { registered.insert(t.id) }
    }
    private func observer(for pid: pid_t) -> AXObserver? {
        if let observer = observers[pid] { return observer }
        var observer: AXObserver?
        guard AXObserverCreate(pid, Self.callback, &observer) == .success, let observer else { return nil }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
        observers[pid] = observer
        return observer
    }
    private func changed(_ element: AXUIElement, _ notification: String) {
        guard let tab = groups.flatMap({ $0.tabs }).first(where: { CFEqual($0.ax, element) }),
            let group = owner(tab), group.focused !== tab
        else { return }
        let value = [read(element, "AXTitle"), read(element, "AXValue"), read(element, "AXDescription")]
            .compactMap { $0 as? String }.joined(separator: " ")
        let keywords = ["未读", "新消息", "任务完成", "已完成", "完成", "成功", "unread", "completed", "done"]
        guard notification == kAXTitleChangedNotification as String
            || keywords.contains(where: { value.localizedCaseInsensitiveContains($0) })
        else { return }
        eventBadges[tab.name] = "•"
        badges[tab.name] = eventBadges[tab.name]
        group.view.needsDisplay = true
    }
}
func refreshBadges() {
    var values = [String: String]()
    if pref.bool(forKey: "badges"),
        let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first
    {
        let root = AXUIElementCreateApplication(dock.processIdentifier)
        AXUIElementSetMessagingTimeout(root, 0.1)
        let wanted = Set(groups.flatMap { $0.tabs.map { $0.name } })
        for list in read(root, "AXChildren") as? [AXUIElement] ?? [] {
            for item in read(list, "AXChildren") as? [AXUIElement] ?? [] {
                if let name = read(item, "AXTitle") as? String, wanted.contains(name),
                    let value = read(item, "AXStatusLabel") as? String, !value.isEmpty
                {
                    values[name] = String(value.prefix(6))
                }
            }
        }
    }
    values.merge(eventBadges) { current, _ in current }
    if values != badges {
        badges = values
        for g in groups { g.position() }
    }
}
struct Options: Codable {
    var height: Int, opacity: Double, delay: Double, bold: Bool, appearance: String, restore: Bool, badges: Bool
    var auto: [String], exclude: [String], rules: [String: Int]
    var maxWidth: Int?, modifier: Int?, detachFull: Bool?, detachSpace: Bool?, autoMinWidth: Int?,
        buttonsAtEnd: Bool?, splitAxis: Int?, badgeColor: Int?
    init() {
        height = pref.integer(forKey: "height"); opacity = pref.double(forKey: "opacity");
        delay = pref.double(forKey: "delay")
        bold = pref.bool(forKey: "bold"); appearance = pref.string(forKey: "appearance") ?? ""
        restore = pref.bool(forKey: "restore"); badges = pref.bool(forKey: "badges")
        auto = pref.stringArray(forKey: "auto") ?? []; exclude = pref.stringArray(forKey: "exclude") ?? []
        rules = pref.dictionary(forKey: "rules") as? [String: Int] ?? [:]
        maxWidth = pref.integer(forKey: "maxWidth")
        modifier = pref.integer(forKey: "modifier"); detachFull = pref.bool(forKey: "detachFull");
        detachSpace = pref.bool(forKey: "detachSpace")
        autoMinWidth = pref.integer(forKey: "autoMinWidth"); buttonsAtEnd = pref.bool(forKey: "buttonsAtEnd")
        splitAxis = pref.integer(forKey: "splitAxis"); badgeColor = pref.integer(forKey: "badgeColor")
    }
    func apply() throws {
        guard (110...360).contains(maxWidth ?? 200), (26...42).contains(height), (0...1).contains(opacity),
            (0...2).contains(modifier ?? 0), (0...2).contains(splitAxis ?? 0),
            colors.indices.contains(badgeColor ?? 0),
            (120...1200).contains(autoMinWidth ?? 300), (0...1).contains(delay),
            ["", "NSAppearanceNameAqua", "NSAppearanceNameDarkAqua"].contains(appearance),
            rules.values.allSatisfy({ colors.indices.contains($0) })
        else { throw CocoaError(.fileReadCorruptFile) }
        let data = try JSONEncoder().encode(self)
        if let fields = try JSONSerialization.jsonObject(with: data) as? [String: Any] {
            for (key, value) in fields { pref.set(value, forKey: key) }
        }
        applyStyle(); refreshBadges()
    }
}
func transfer(_ importing: Bool) {
    NSApp.activate(ignoringOtherApps: true)
    do {
        if importing {
            let panel = NSOpenPanel(); panel.allowedContentTypes = [.json]
            if panel.runModal() == .OK, let url = panel.url {
                let settings = try JSONDecoder().decode(Options.self, from: Data(contentsOf: url))
                try settings.apply()
            }
        } else {
            let panel = NSSavePanel(); panel.nameFieldStringValue = "TabNest.json"
            if panel.runModal() == .OK, let url = panel.url {
                let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
                try encoder.encode(Options()).write(to: url, options: .atomic)
            }
        }
    } catch { NSAlert(error: error).runModal() }
}

func permissions() {
    NSWorkspace.shared.open(
        URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
}
final class Controller: NSObject, NSApplicationDelegate, NSMenuDelegate {
    var status: NSStatusItem!, timer: Timer?, tick = 0, trusted = false
    let drag = Drag(), motion = MoveTracker()
    let badgeWatcher = BadgeWatcher()
    var monitor: Any?, spaceObserver: NSObjectProtocol?, spaceRefreshTimer: Timer?, spaceChangePending = false
    var locked = false
    func detectMotion() {
        guard trusted, motion.moving == nil, NSEvent.pressedMouseButtons & 1 != 0 else { return }
        let point = NSEvent.mouseLocation
        let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier
        if let g = groups.first(where: {
            !$0.hidden && $0.second == nil && $0.active.app.processIdentifier == pid
                && $0.rect.insetBy(dx: -8, dy: -8).contains(point)
        }) {
            motion.begin(g)
        }
    }
    func activeSpaceDidChange() {
        spaceChangePending = true
        motion.stop()
        for g in groups { g.hide() }
        spaceRefreshTimer?.invalidate()
        spaceRefreshTimer = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: false) { [weak self] _ in
            guard let self = self, self.trusted, !self.locked else { return }
            self.spaceChangePending = false
            let ids = visibleIDs()
            for g in groups {
                g.pausedUntil = .distantPast
                g.sync(ids, true)
            }
        }
    }
    func applicationDidFinishLaunching(_ notification: Notification) {
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        status.button?.image = NSImage(
            systemSymbolName: "rectangle.on.rectangle", accessibilityDescription: "TabNest")
        status.button?.toolTip = "TabNest"
        let menu = NSMenu(); menu.delegate = self; status.menu = menu
        applyStyle()
        spaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.activeSpaceDidChange() }
        monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .leftMouseUp]) {
            [weak self] event in
            guard let self = self, self.trusted, !self.locked else { return }
            if event.type == .leftMouseUp {
                self.motion.stop()
                if self.drag.down {
                    if self.drag.ready {
                        self.drag.end(at: NSEvent.mouseLocation, stack: Surface.visible())
                    } else {
                        self.drag.reset()
                    }
                }
            } else {
                self.detectMotion()
                self.drag.mouseDown(event)
            }
        }
        timer = Timer.scheduledTimer(withTimeInterval: 0.055, repeats: true) { [weak self] _ in self?.poll() }
        if !pref.bool(forKey: "intro") {
            pref.set(true, forKey: "intro")
            openSettings(.help)
        } else if !AXIsProcessTrusted() {
            openSettings(.general)
        }
    }
    func applicationWillTerminate(_ notification: Notification) {
        if let observer = spaceObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
            spaceObserver = nil
        }
        spaceRefreshTimer?.invalidate()
        if trusted { storeList(groups.map { $0.saved }, "session") }
    }
    func poll() {
        tick += 1
        if tick % 10 == 1 {
            locked =
                (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool == true
            if locked {
                if motion.moving != nil { motion.stop() }
                if drag.down { drag.reset() }
            }
        }
        guard !locked else { return }
        if !trusted {
            guard tick % 12 == 1, AXIsProcessTrusted() else { return }
            trusted = true
            if pref.bool(forKey: "restore") { restore(savedList("session")) }
        }
        if tick % 40 == 0 && !AXIsProcessTrusted() {
            drag.reset(); motion.stop(); trusted = false; groups.forEach { $0.hide() }; return
        }
        if drag.fastTimer == nil { drag.poll() }
        if !groups.isEmpty {
            badgeWatcher.refresh()
            if drag.down && motion.moving == nil { detectMotion() }
            if !spaceChangePending && drag.fastTimer == nil && (tick % 3 == 0 || tick % 16 == 0) {
                let ids = visibleIDs()
                for g in groups where g !== motion.moving { g.sync(ids, tick % 16 == 0) }
            }
        }
        if tick % 55 == 0 && !drag.down {
            if !groups.isEmpty { refreshBadges() }
            storeList(groups.map { $0.saved }, "session")
            let auto = pref.stringArray(forKey: "auto") ?? []
            if !auto.isEmpty && !drag.down {
                let all = windows()
                for id in auto {
                    let ts = all.filter {
                        $0.bundle == id && owner($0) == nil
                            && ($0.frame?.width ?? 0) >= CGFloat(pref.integer(forKey: "autoMinWidth"))
                    }
                    if let existing = groups.first(where: { !$0.locked && $0.tabs.allSatisfy { $0.bundle == id } })
                    {
                        ts.forEach { existing.add($0) }
                    } else {
                        makeGroup(ts)
                    }
                }
            }
        }
    }
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        if AXIsProcessTrusted() {
            let all = windows(), free = all.filter { owner($0) == nil }
            let create = menu.sub(L("新建分组", "New Group"))
            if free.count < 2 {
                create.addItem(
                    withTitle: L("需要两个未分组的窗口", "Open two ungrouped windows"), action: nil, keyEquivalent: "")
            } else {
                create.item(L("全部未分组窗口", "All Ungrouped Windows")) { makeGroup(free) }
                for (name, ts) in Dictionary(grouping: free, by: { $0.name }) where ts.count > 1 {
                    create.item(name + " (\(ts.count))") { makeGroup(ts) }
                }
                create.line()
                for t in free {
                    let sub = create.sub(String((t.name + " · " + t.label).prefix(60)))
                    candidates(sub, free.filter { $0 !== t }) { other in makeGroup([t, other]) }
                }
            }
            menu.line()
            for g in groups {
                let sub = menu.sub(String(g.label.prefix(60)))
                candidates(sub, g.tabs) { g.select($0) }
                sub.line(); sub.item(L("分组管理", "Manage Group")) {}.submenu = g.menu(nil)
            }
            if !groups.isEmpty {
                menu.item(L("解散全部未锁定分组", "Dissolve Unlocked Groups")) {
                    for g in groups where !g.locked { g.dissolve() }
                }
            }
            let presets = savedList("presets")
            if !presets.isEmpty {
                let sub = menu.sub(L("已保存分组", "Saved Groups"))
                for s in presets {
                    let actions = sub.sub(s.name)
                    actions.item(L("恢复", "Restore")) { restore([s], true) }
                    actions.item(L("删除此记录", "Forget")) {
                        storeList(presets.filter { $0.name != s.name }, "presets")
                    }
                }
            }
        } else {
            menu.item(L("允许辅助功能…", "Allow Accessibility…")) { permissions() }
        }
        menu.line()
        menu.item(L("设置…", "Settings…")) { openSettings() }
        menu.item(L("使用指南", "Quick Guide")) { openSettings(.help) }
        menu.item(L("退出 TabNest", "Quit TabNest")) { NSApp.terminate(nil) }
    }
}
pref.register(defaults: [
    "height": 30, "opacity": 0.9, "delay": 0.15, "restore": true, "badges": true, "autoMinWidth": 300, "badgeColor": 3,
    "maxWidth": 200,
])
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
#if !TEST
    let controller = Controller()
    app.delegate = controller
    app.run()
#endif
