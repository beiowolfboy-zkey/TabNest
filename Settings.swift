import Cocoa
import SwiftUI
import ServiceManagement

private typealias ValueState<T> = SwiftUI.State<T>
enum Page: Int, CaseIterable, Identifiable {
    case help, general, grouping, tabs, saved, color, about
    var id: Int { rawValue }
    var title: String {
        [
            L("使用方法", "How to Use"), L("通用", "General"), L("分组", "Grouping"), L("标签页栏", "Tab Bar"),
            L("已保存的组", "Saved Groups"), L("颜色", "Colors"), L("关于", "About"),
        ][rawValue]
    }
    var icon: String {
        [
            "questionmark.circle", "gearshape", "rectangle.3.group", "macwindow", "square.stack", "paintpalette",
            "info.circle",
        ][rawValue]
    }
}

final class SettingsState: ObservableObject {
    @Published var page: Page = .tabs
    @Published var revision = 0
    var window: NSWindow?
    func present(_ requested: Page?) {
        if let page = requested { self.page = page }
        if window == nil {
            let w = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 738, height: 675),
                styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
            w.title = L("TabNest 设置", "TabNest Settings")
            w.isReleasedWhenClosed = false
            w.contentView = NSHostingView(rootView: SettingsView(model: self).defaultAppStorage(pref))
            w.contentMinSize = CGSize(width: 690, height: 515)
            w.center(); w.setFrameAutosaveName("TabNestPreferences")
            window = w
        }
        revision += 1
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}
let preferences = SettingsState()
func openSettings(_ page: Page? = nil) { preferences.present(page) }

// Native ticks are visual landmarks. Intermediate values are deliberately
// accepted, and the adjacent stepper provides one-unit adjustments.
struct GraduatedSlider: NSViewRepresentable {
    @Binding var value: Int
    var title: String
    var range: ClosedRange<Int>
    var ticks: Int
    final class Link: NSObject {
        var slider: GraduatedSlider
        init(_ slider: GraduatedSlider) { self.slider = slider }
        @objc func update(_ s: NSSlider) {
            let rounded = Int(s.doubleValue.rounded())
            if rounded != slider.value { slider.value = rounded }
        }
    }
    func makeCoordinator() -> Link { Link(self) }
    func makeNSView(context: Context) -> NSSlider {
        let s = NSSlider(
            value: Double(value), minValue: Double(range.lowerBound), maxValue: Double(range.upperBound),
            target: context.coordinator, action: #selector(Link.update(_:)))
        s.isContinuous = true; s.numberOfTickMarks = ticks; s.tickMarkPosition = .below
        s.allowsTickMarkValuesOnly = false
        s.setAccessibilityLabel(title)
        s.setContentHuggingPriority(.defaultLow, for: .horizontal)
        return s
    }
    func updateNSView(_ s: NSSlider, context: Context) {
        context.coordinator.slider = self
        if Int(s.doubleValue.rounded()) != value { s.doubleValue = Double(value) }
    }
}

struct ScaleRow: View {
    let title: String
    let unit: String
    let range: ClosedRange<Int>
    let ticks: Int
    let standard: Int
    @Binding var value: Int
    var body: some View {
        VStack(spacing: 4) {
            HStack(spacing: 8) {
                Text(title)
                Spacer()
                Button(action: { value = standard }) { Image(systemName: "arrow.counterclockwise") }
                    .buttonStyle(.plain).foregroundStyle(.secondary)
                    .help(L("还原为 ", "Reset to ") + String(standard) + unit)
                    .accessibilityLabel(L("还原", "Reset") + " " + title)
                Text(String(value) + unit).monospacedDigit().foregroundStyle(.primary).frame(
                    minWidth: 58, alignment: .trailing)
                Stepper(title, value: $value, in: range).labelsHidden().controlSize(.small)
            }
            GraduatedSlider(value: $value, title: title, range: range, ticks: ticks).frame(height: 24)
            HStack {
                Text(String(range.lowerBound) + unit)
                Spacer()
                Text(String((range.lowerBound + range.upperBound) / 2) + unit)
                Spacer()
                Text(String(range.upperBound) + unit)
            }.font(.caption).monospacedDigit().foregroundStyle(.secondary).padding(.horizontal, 3)
        }.padding(.vertical, 3)
    }
}
func redrawStrips() {
    for g in groups { g.view.reveal(); g.redraw() }
}
struct SettingsView: View {
    @ObservedObject var model: SettingsState
    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 2) {
                ForEach(Page.allCases) { page in
                    let selected = model.page == page
                    Button {
                        model.page = page
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: page.icon).font(.system(size: 16)).frame(width: 21)
                                .foregroundColor(selected ? .white : .accentColor)
                            Text(page.title).fontWeight(selected ? .semibold : .regular)
                            Spacer()
                        }
                        .foregroundStyle(selected ? Color.white : Color.primary)
                        .padding(.horizontal, 10).frame(height: 32)
                        .background(
                            selected ? Color.accentColor : Color.clear, in: RoundedRectangle(cornerRadius: 7)
                        )
                        .contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
                Spacer()
            }.padding(10).frame(width: 184).background(.thinMaterial)
            Rectangle().fill(Color(nsColor: .separatorColor)).frame(width: 1)
            Form {
                switch model.page {
                case .help: GuidePane()
                case .general: GeneralPane(model: model)
                case .grouping: GroupingPane()
                case .tabs: TabPane()
                case .saved: SavedPane()
                case .color: ColorPane()
                case .about: AboutPane()
                }
            }.formStyle(.grouped).id("\(model.page.id)-\(model.revision)")
        }.frame(minWidth: 690, minHeight: 515)
    }
}
struct TabPane: View {
    @AppStorage("appearance") var appearance = ""
    @AppStorage("opacity") var opacity = 0.90
    @AppStorage("height") var barHeight = 30
    @AppStorage("maxWidth") var maxWidth = 200
    @AppStorage("bold") var bold = false
    @AppStorage("buttonsAtEnd") var atEnd = false
    @AppStorage("splitAxis") var axis = 0
    @AppStorage("badges") var showBadges = false
    @AppStorage("badgeColor") var badgeColor = 1
    var body: some View {
        Section {
            Picker(L("外观", "Appearance"), selection: $appearance) {
                Text(L("跟随系统", "System")).tag("")
                Text(L("浅色", "Light")).tag("NSAppearanceNameAqua")
                Text(L("深色", "Dark")).tag("NSAppearanceNameDarkAqua")
            }.pickerStyle(.segmented).onChange(of: appearance) { applyStyle() }
            ScaleRow(
                title: L("标签页栏透明度", "Bar transparency"), unit: "%", range: 0...100, ticks: 11, standard: 10,
                value: Binding(
                    get: { Int(((1 - opacity) * 100).rounded()) },
                    set: {
                        opacity = 1 - Double($0) / 100; redrawStrips()
                    }))
            ScaleRow(
                title: L("标签页大小", "Tab height"), unit: " pt", range: 26...42, ticks: 17, standard: 30,
                value: $barHeight
            )
            .onChange(of: barHeight) { applyStyle() }
            ScaleRow(
                title: L("标签最大宽度", "Maximum tab width"), unit: " pt", range: 110...360, ticks: 11, standard: 200,
                value: $maxWidth
            )
            .onChange(of: maxWidth) { redrawStrips() }
            Toggle(L("以粗体显示标签页标题", "Bold tab titles"), isOn: $bold).onChange(of: bold) { redrawStrips() }
            Picker(L("按钮位置", "Button position"), selection: $atEnd) {
                Text(L("紧跟标签页", "After tabs")).tag(false)
                Text(L("靠右", "Right edge")).tag(true)
            }.onChange(of: atEnd) { redrawStrips() }
            Picker(L("分屏浏览方向", "Split direction"), selection: $axis) {
                Text(L("每次询问", "Ask each time")).tag(0)
                Text(L("左右分屏", "Side by side")).tag(1)
                Text(L("上下分屏", "Top and bottom")).tag(2)
            }
        } header: {
            Text(Page.tabs.title)
        } footer: {
            Text(
                L(
                    "0% 为实色，100% 为全透明。短标题会自动收窄。",
                    "0% is solid and 100% is transparent. Short tabs fit their titles."))
        }
        Section(L("通知", "Notifications")) {
            Toggle(L("在标签页上显示 App 的通知标记", "Show Dock badges on tabs"), isOn: $showBadges)
                .onChange(of: showBadges) { refreshBadges() }
            SwatchPicker(title: L("标记颜色", "Badge color"), choice: $badgeColor)
                .disabled(!showBadges).onChange(of: badgeColor) { redrawStrips() }
        }
    }
}

struct GroupingPane: View {
    @AppStorage("delay") var delay = 0.15
    @AppStorage("modifier") var modifier = 0
    @AppStorage("detachFull") var full = false
    @AppStorage("detachSpace") var space = false
    @AppStorage("autoMinWidth") var limit = 300
    var body: some View {
        Section {
            Picker(L("修饰键", "Modifier key"), selection: $modifier) {
                ForEach(0..<3, id: \.self) { i in Text(["⇧ Shift", "⌃ Control", "⌥ Option"][i]).tag(i) }
            }
            ScaleRow(
                title: L("合并预览延时", "Preview delay"), unit: " ms", range: 0...1000, ticks: 11, standard: 150,
                value: Binding(get: { Int((delay * 1000).rounded()) }, set: { delay = Double($0) / 1000 }))
        } header: {
            Text(L("拖移分组", "Group by Dragging"))
        } footer: {
            Text(
                L(
                    "指针进入目标窗口后开始计时。看到预览时松开鼠标即可合并。",
                    "Timing starts over a target window. Release when the preview appears."))
        }
        Section(L("分组行为", "Group Behavior")) {
            behavior(L("进入全屏幕时", "Entering full screen"), $full)
            behavior(L("移到其他空间时", "Moving to another Space"), $space)
        }
        Section(L("排除的 App", "Excluded Apps")) { AppRules(key: "exclude") }
        Section {
            AppRules(key: "auto")
            Stepper(L("最小窗口宽度", "Minimum width") + "   \(limit) pt", value: $limit, in: 120...1200, step: 10)
        } header: {
            Text(L("自动分组的 App", "Auto-grouped Apps"))
        } footer: {
            Text(
                L(
                    "同一个 App 的普通窗口会自动加入同一组。小于设定宽度的窗口不参与自动分组。",
                    "Standard windows from the same app are grouped together above this width."))
        }
    }
    func behavior(_ title: String, _ selection: Binding<Bool>) -> some View {
        Picker(title, selection: selection) {
            Text(L("保留标签页（挂起）", "Keep tab (suspend)")).tag(false)
            Text(L("从组中移除", "Remove from group")).tag(true)
        }
    }
}

func appCandidates() -> [String: String] {
    var list = [String: String]()
    for app in NSWorkspace.shared.runningApplications
    where app.activationPolicy == .regular && app != NSRunningApplication.current {
        if let id = app.bundleIdentifier { list[id] = app.localizedName ?? id }
    }
    return list
}
struct AppRules: View {
    let key: String
    @ValueState private var ids: [String] = []
    @ValueState private var apps = [String: String]()
    func reload() { ids = pref.stringArray(forKey: key) ?? []; apps = appCandidates() }
    var body: some View {
        if ids.isEmpty { Text(L("没有 App", "No apps")).foregroundStyle(.secondary) }
        ForEach(ids, id: \.self) { id in
            HStack {
                Text(apps[id] ?? id).help(id)
                Spacer()
                Button(action: {
                    ids.removeAll { $0 == id }; pref.set(ids, forKey: key)
                }) {
                    Image(systemName: "minus.circle.fill")
                }.buttonStyle(.plain).foregroundStyle(.secondary).help(L("移除", "Remove"))
            }
        }
        Menu(L("从正在运行的 App 中添加…", "Add from running apps…")) {
            ForEach(
                apps.keys.sorted(by: { (apps[$0] ?? "") < (apps[$1] ?? "") }).filter { !ids.contains($0) },
                id: \.self
            ) { id in
                Button(apps[id] ?? id) {
                    ids.append(id); pref.set(ids, forKey: key)
                    if key == "exclude" {
                        for g in groups { for t in g.tabs where t.bundle == id && owner(t) === g { g.drop(t) } }
                    }
                }
            }
        }.onAppear { reload() }.onReceive(
            NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)
        ) { _ in reload() }
    }
}
struct GeneralPane: View {
    @ObservedObject var model: SettingsState
    @AppStorage("restore") var restoreSession = true
    @ValueState private var login = SMAppService.mainApp.status == .enabled
    var body: some View {
        Section(Page.general.title) {
            Toggle(
                L("登录时启动", "Launch at login"),
                isOn: Binding(
                    get: { login },
                    set: { on in
                        do {
                            if on {
                                try SMAppService.mainApp.register()
                            } else {
                                try SMAppService.mainApp.unregister()
                            }
                        } catch { NSAlert(error: error).runModal() }
                        login = SMAppService.mainApp.status == .enabled
                        if SMAppService.mainApp.status == .requiresApproval {
                            SMAppService.openSystemSettingsLoginItems()
                        }
                    }))
            Toggle(L("启动时恢复上次分组", "Restore groups at launch"), isOn: $restoreSession)
            LabeledContent(L("界面语言", "Language")) { Text(L("跟随系统", "System")) }
        }
        Section(L("辅助功能", "Accessibility")) {
            PermissionRow()
        }
        Section(L("设置文件", "Settings file")) {
            HStack {
                Button(L("导入设置…", "Import…")) {
                    transfer(true); model.revision += 1
                }
                Button(L("导出设置…", "Export…")) { transfer(false) }
            }
        }
    }
}
struct PermissionRow: View {
    @ValueState private var ready = AXIsProcessTrusted()
    var body: some View {
        if !ready {
            if Bundle.main.bundleURL.path.hasPrefix("/Volumes/") {
                Text(
                    L(
                        "当前从磁盘卷启动。请把 TabNest 拖到「应用程序」，退出此副本后从「应用程序」打开。",
                        "Running from a mounted volume. Copy TabNest into Applications, quit this copy, then open the installed app."
                    )
                )
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            } else {
                Text(
                    L(
                        "拖移合并需要辅助功能权限。若更新后开关已开启但仍未授权，请移除旧条目，再添加「应用程序」里的 TabNest。",
                        "Grouping needs Accessibility access. If it is enabled but unavailable after an update, remove the old entry and add TabNest from Applications again."
                    )
                )
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        HStack {
            Label(
                ready ? L("已授权", "Access granted") : L("需要授权", "Access required"),
                systemImage: ready ? "checkmark.circle.fill" : "exclamationmark.circle"
            )
            .foregroundStyle(ready ? Color.green : Color.orange)
            Spacer()
            Button(L("打开辅助功能设置", "Open Accessibility Settings")) { permissions() }
        }.onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            ready = AXIsProcessTrusted()
        }
    }
}
struct SwatchPicker: View {
    let title: String
    @Binding var choice: Int
    var body: some View {
        HStack {
            Text(title).lineLimit(1)
            Spacer()
            ForEach(colors.indices, id: \.self) { i in
                Button(action: { choice = i }) {
                    Circle().fill(Color(nsColor: colors[i])).frame(width: 17, height: 17)
                        .overlay {
                            if choice == i {
                                Image(systemName: "checkmark").font(.system(size: 10, weight: .bold))
                                    .foregroundStyle(.white)
                            }
                        }
                }.buttonStyle(.plain).help(colorNames[i]).accessibilityLabel(colorNames[i])
            }
        }
    }
}
struct ColorPane: View {
    @ValueState private var rules = pref.dictionary(forKey: "rules") as? [String: Int] ?? [:]
    @ValueState private var apps = appCandidates()
    func save(_ id: String, _ value: Int) {
        if value == 0 { rules.removeValue(forKey: id) } else { rules[id] = value }
        pref.set(rules, forKey: "rules")
        for g in groups { for t in g.tabs where t.bundle == id { t.color = value }; g.redraw() }
    }
    var body: some View {
        Section {
            ForEach(Set(apps.keys).union(rules.keys).sorted(), id: \.self) { id in
                SwatchPicker(
                    title: apps[id] ?? id, choice: Binding(get: { rules[id] ?? 0 }, set: { save(id, $0) })
                ).help(id)
            }
        } header: {
            Text(L("按 App 自动配色", "App colors"))
        } footer: {
            Text(
                L(
                    "选择第一项可恢复默认颜色。右键点击标签还可以为单个标签或整组配色。",
                    "The first swatch restores the default. Right-click a tab for individual or group colors."))
        }.onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            apps = appCandidates(); rules = pref.dictionary(forKey: "rules") as? [String: Int] ?? [:]
        }
    }
}
struct SavedPane: View {
    @ValueState private var items = savedList("presets")
    var body: some View {
        Section {
            if items.isEmpty {
                Label(L("尚未保存分组", "No saved groups"), systemImage: "square.stack").foregroundStyle(.secondary)
            }
            ForEach(items, id: \.name) { s in
                HStack {
                    VStack(alignment: .leading) {
                        Text(s.name).fontWeight(.medium)
                        Text(s.tabs.map { $0.alias.isEmpty ? $0.title : $0.alias }.joined(separator: " · "))
                            .lineLimit(2).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button(L("恢复", "Restore")) { restore([s], true) }
                    Button(L("删除", "Delete"), role: .destructive) {
                        items.removeAll { $0.name == s.name }; storeList(items, "presets")
                    }
                }
            }
        } header: {
            Text(Page.saved.title)
        } footer: {
            Text(
                L(
                    "右键点击标签，选「保存分组」。恢复时仅匹配已打开、尚未分组的窗口。",
                    "Right-click a tab and choose Save Group. Restore matches only open, ungrouped windows."))
        }.onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            items = savedList("presets")
        }
    }
}
struct GuidePane: View {
    @AppStorage("modifier") var modifier = 0
    func tip(_ symbol: String, _ title: String, _ info: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol).font(.system(size: 17)).foregroundStyle(Color.accentColor).frame(width: 24)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).fontWeight(.semibold)
                Text(info).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }.padding(.vertical, 5)
    }
    var body: some View {
        let key = ["Shift", "Control", "Option"][modifier]
        Section(Page.help.title) {
            PermissionRow()
            tip(
                "plus.rectangle.on.rectangle", L("创建组", "Create a group"),
                L(
                    "按住 \(key) 拖动窗口标题栏到另一窗口上。出现预览后松开，也可以从菜单栏选择「新建分组」。",
                    "Hold \(key) and drag a title bar over another window. Release on the preview, or use New Group in the menu bar."
                ))
            tip(
                "cursorarrow.click", L("切换和排序", "Switch and reorder"),
                L(
                    "点击标签切换窗口，当前标签在深色模式下更亮，浅色模式下更深。拖动改变顺序，滚动查看更多标签。",
                    "Click to switch to a window. The active tab is brighter in dark mode and darker in light mode. Drag to reorder and scroll for more tabs.")
            )
            tip(
                "arrow.up.and.down.and.arrow.left.and.right", L("移动整个组", "Move a group"),
                L(
                    "拖动原窗口的标题栏、标签栏空白处，或按 Option 拖动标签。",
                    "Drag the title bar or an empty part of the tab bar, or Option-drag a tab."))
            tip(
                "arrow.up.right.square", L("移出分组", "Detach a tab"),
                L("将标签拖出标签栏，或点标签右侧箭头。窗口会保持打开。", "Drag out a tab or click its arrow. The window stays open."))
            tip(
                "rectangle.split.2x1", L("分屏浏览", "Split view"),
                L(
                    "点分屏按钮选择另一个窗口。拖动分隔条调整大小。",
                    "Use the split button to pick another window. Drag the divider to resize."))
            tip(
                "paintpalette", L("颜色与分组", "Colors and groups"),
                L("右键点击标签可以重命名、配色、锁定和保存分组。", "Right-click a tab to rename it, set colors, lock or save the group.")
            )
        }
    }
}
struct AboutPane: View {
    var body: some View {
        Section(Page.about.title) {
            HStack(spacing: 16) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 72, height: 72)
                VStack(alignment: .leading, spacing: 4) {
                    Text("TabNest").font(.title2.bold())
                    Text("0.9.5 · Apple Silicon · macOS 26+").foregroundStyle(.secondary)
                }
            }
            Text(
                L(
                    "离线运行。分组、标签标题和设置仅保存在这台 Mac 上。",
                    "Works offline. Groups, tab titles and settings stay on this Mac."))
        }
    }
}
