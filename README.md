# TabNest 0.9.0 · 测试版 / Beta

Apple Silicon · macOS 27.3 · 简体中文 / English

## 安装

1. 打开磁盘映像，把 TabNest 拖到 Applications。建议先退出 GroupShelf，避免同时移动同一窗口。
2. 从「应用程序」启动 TabNest。程序只显示在菜单栏，图标为两个叠放的矩形。
3. 在「系统设置 → 隐私与安全性 → 辅助功能」允许 TabNest。仅在信任源码和安装包来源时授权。分发包为本机临时签名，未经 Apple 公证，其他 Mac 可能拒绝运行。可用源码自行构建。
4. 打开两个普通窗口。按住 Shift 拖动一个窗口的标题栏到另一个窗口上，等到蓝色预览出现再松开。也可以点菜单栏的「新建分组」，依次选两个窗口。

## 操作

- 点击标签切换，拖动排序，拖离标签栏拆分，拖到另一组的标签栏加入。滚动查看溢出标签。双击最大化或还原。中键请求原程序关窗。
- 按住 Option 拖动标签移动整组。也可以拖动原窗口标题栏或边缘，松开后同步其他窗口。
- 右端三个按钮依次为窗口列表和组管理、分屏、添加。分屏时拖动中线调整比例。每组同时支持一对分屏。
- 右键重命名、配色、锁定、合并、保存或解散。解散保留所有窗口。锁定限制标签的移动和移除。已启用自动分组时，先在设置中关闭对应应用的自动分组，避免拆分后再次成组。
- 在菜单栏设置外观、自动分组、排除应用、Dock 角标、登录启动等。JSON 设置导出不含分组、窗口标题、登录项或系统权限。
- 保存与自动恢复仅尝试匹配当前桌面已打开的窗口。窗口标题相同或发生变化时可能匹配错误。不会自动打开文档。保存同名分组会更新旧记录。
- 手动更新前先退出旧版本。更新后系统可能要求重新授权。

## 范围与隐私

离线运行，无账号、订阅、搜索或全局快捷键。使用辅助功能读取和移动窗口，通过系统窗口列表确定前后顺序，以独立面板显示标签栏。窗口仍由原应用管理。分组记录包含窗口标题、应用标识、位置和自定义名称，保存在本机用户偏好设置中。请留意标题可能含敏感信息。

优先使用同一桌面上的标准可缩放窗口。固定尺寸、最小宽高、原生全屏、跨桌面、台前调度、系统原生标签页与特殊浮窗可能造成重叠、失联或错位。依赖非公开的 _AXUIElementGetWindow 映射窗口编号，系统更新可能影响兼容性。角标仅限 Dock 提供可读文本的应用。未提供命令行控制、AppleScript 接口或多组分屏配对。

## Build & use

Drag TabNest into Applications. Quit other grouping utilities before using it. Launch the menu bar app and grant Accessibility access only if you trust the build. This ad hoc signed beta is not notarized. macOS may block copies shared with other users.

Shift-drag a window by its title bar over another until a blue preview appears, or choose New Group from the menu bar. Drag tabs to reorder or detach. Option-drag to move the group. Right-click for names, colors, locking, saving and dissolving. The right buttons list tabs, split the view and add windows. Restore matches existing windows on the current desktop. Titles, app IDs, geometry and aliases are stored locally. No network, account, search or global hotkeys. Full screen, Spaces, nonstandard windows and minimum window sizes can interfere with alignment.

With Swift and macOS 27.3 SDK installed, run the following in the source folder. The integration test uses two temporary helper windows and requires Accessibility for the test process. The test does not change existing user windows.

    bash build.sh
    bash test.sh && ./build/Test
    bash build.sh dmg

Outputs are in build/. The app icon is drawn locally by Icon.swift. All source files and scripts are included in the source archive.
