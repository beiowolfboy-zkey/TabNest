# TabNest 0.9.5 · 测试版 / Beta

Apple Silicon (arm64) · macOS 26.0+ · 简体中文 / English

## 简介

TabNest 是一款 macOS 菜单栏窗口整理工具：把跨应用的多个窗口收拢到同一组标签里，像浏览器标签页一样切换、排序、分屏和整组移动，也支持对分组重命名、配色、锁定与保存。分组记录只保存在本机，离线运行，不涉及账号、订阅或全局快捷键。

## 使用方法

> 首次使用需在「系统设置 → 隐私与安全性 → 辅助功能」中允许 TabNest。

| 操作 | 说明 |
| --- | --- |
| **创建组** | 按住 Shift 拖动窗口标题栏到另一窗口上，出现预览后松开；也可以从菜单栏选择「新建分组」。 |
| **切换和排序** | 点击标签切换窗口，当前标签在深色模式下更亮，浅色模式下更深；拖动标签改变顺序，滚动查看更多标签。 |
| **移动整个组** | 拖动原窗口的标题栏、标签栏空白处，或按住 Option 拖动标签。 |
| **移出分组** | 将标签拖出标签栏，或点击标签右侧箭头；窗口会保持打开。 |
| **分屏浏览** | 点分屏按钮选择另一个窗口；拖动分隔条调整大小。 |
| **颜色与分组** | 右键点击标签可以重命名、配色、锁定和保存分组。 |

## 0.9.5 更新

- 新增从 Finder 拖文件经过标签时自动切换功能，停留约 0.35 秒后切换到目标应用。
- 标签角标默认开启，显示应用通过 macOS Dock 提供的通知数字或状态文字。
- TabNest 也会监听非当前标签的辅助功能标题和值变化，检测到任务完成、成功、新消息等文字时显示红点。不同 App 暴露的信息不同。

## 0.9.4 更新

- 深色模式下，当前标签的底色更亮，其他标签的底色更深。浅色模式保持原有配色。
- Mac 版改用固定的本地签名，方便系统在后续更新时识别同一应用。首次从临时签名版本升级时，系统可能要求重新授权。

## 0.9.3 更新

- 修复切换桌面后同组窗口仍能联动、标签栏却留在其他桌面的问题。标签栏、圆角衔接窗口和分屏分隔条随组成员显示，当前桌面没有组成员时自动隐藏。

## 0.9.2 更新

- 拖动时按照系统窗口编号和实际位置识别移动的窗口，松手后再通过辅助功能确认合并。针对豆包和 ChatGPT 主窗口测试了两个拖动方向。出现蓝色边框和「松开鼠标合并窗口」后松手。
- 支持先拖动再按住 Shift 以及取消预览。鼠标要进入另一个窗口的可见区域，只有两个窗口边缘相交不会触发合并。若目标被其他窗口遮住，请先露出一部分。
- 使用通用 arm64 指令集，最低系统版本为 macOS 26.0。适用于运行此系统或更高版本的 Apple 芯片 Mac，不含 Intel 架构。开发机运行 macOS 27.3，未逐一实测各芯片和每个系统小版本。

## 从 0.9.0 或 0.9.1 更新

先在菜单栏退出旧版，再用新版本替换「应用程序」中的 TabNest。沿用之前的分组记录和偏好。旧版 50% 不透明度对应新版 50% 透明度，旧版 90% 不透明度对应新版 10% 透明度。若辅助功能失效，请在系统设置中重新允许新版应用。

## 设置

点击菜单栏的两个叠放矩形，选择「设置…」。滑块拖动时实时生效，可用数值旁的上下箭头微调，也可点回转箭头还原。

| 位置 | 选项 | 范围与默认值 |
| --- | --- | --- |
| 分组 | 合并预览延时 | 0–1000 ms，默认 150 ms，微调 1 ms |
| 标签页栏 | 标签页栏透明度 | 0–100%，默认 10%，0% 实色，100% 只保留文字、图标和状态指示 |
| 标签页栏 | 标签页大小 | 高度 26–42 pt，默认 30 pt |
| 标签页栏 | 标签最大宽度 | 110–360 pt，默认 200 pt |

默认按住 Shift 拖移。指针移到可分组的目标上时开始计时，换目标会从头计时。0 ms 表示识别目标后立即显示预览。实际出现时间还受窗口响应和屏幕刷新影响。可在「分组」改为 Control 或 Option。全屏或跨空间时默认挂起，跨空间检测依据窗口可见性推断。可在这里选择排除或自动分组的 App，自动分组默认忽略宽度不足 300 pt 的窗口。

## 安装

1. 打开磁盘映像，把 TabNest 拖到 Applications。请勿直接从 DMG 中运行。建议先退出 GroupShelf，避免同时移动同一窗口。
2. 从「应用程序」启动 TabNest。程序只显示在菜单栏，图标为两个叠放的矩形。
3. 仅在信任来源时，在「系统设置 → 隐私与安全性」按系统提示授权。首次从临时签名切换到固定签名时，可能需要重新授权一次。本地构建未经 Apple 公证，其他 Mac 可能拒绝运行。
4. 打开两个普通窗口。按住 Shift 拖动一个窗口的标题栏到另一个窗口上，等到蓝色预览出现再松开。也可以点菜单栏的「新建分组」，依次选两个窗口。

## 操作

- 当前标签使用白字，底色在深色模式下更亮，浅色模式下更深。点击标签切换，拖动排序，拖离标签栏或点击右侧小箭头拆分，拖到另一组的标签栏加入。滚动查看溢出标签。双击最大化或还原。中键请求原程序关窗。
- 从 Finder 或浏览器拖文件、文字、图片、链接等内容经过标签时，停留约 0.35 秒会自动切换到该标签，再把内容拖入窗口内容区。
- 拖动标签栏空白处或按住 Option 拖动标签，可移动整组。普通模式下拖动原窗口标题栏或边缘，后台窗口会同步跟随，松手后再次校正。慢速 App 仍可能短暂落后。
- 标签后的按钮依次为分屏、窗口列表和组管理、添加。可在设置中让按钮靠右。分屏时拖动中线调整比例。每组同时支持一对分屏。
- 右键重命名、配色、锁定、合并、保存或解散。解散保留所有窗口。锁定限制标签的移动和移除。已启用自动分组时，先在设置中关闭对应应用的自动分组，避免拆分后再次成组。
- 在菜单栏设置外观、自动分组、排除应用、Dock 角标、登录启动等。Dock 角标默认显示在标签上，可在设置中关闭。JSON 设置导出不含分组、窗口标题、登录项或系统权限。
- 保存与自动恢复仅尝试匹配当前桌面已打开的窗口。窗口标题相同或发生变化时可能匹配错误。不会自动打开文档。保存同名分组会更新旧记录。
- 手动更新前先退出旧版本。更新后系统可能要求重新授权。

## 范围与隐私

离线运行，无账号、订阅、搜索或全局快捷键。使用辅助功能读取和移动窗口，通过系统窗口列表确定前后顺序，以独立面板显示标签栏。窗口仍由原应用管理。分组记录包含窗口标题、应用标识、位置和自定义名称，保存在本机用户偏好设置中。请留意标题可能含敏感信息。

优先使用同一桌面上的标准可缩放窗口。固定尺寸、最小宽高、原生全屏、跨桌面、台前调度、系统原生标签页与特殊浮窗可能造成重叠、失联或错位。优先使用非公开的 _AXUIElementGetWindow 映射窗口编号。获取不到编号时，在同一进程中匹配位置与尺寸相同的唯一窗口，多个窗口完全重叠时会跳过有歧义的匹配。角标优先读取 Dock 提供的通知文本，也会读取应用窗口的辅助功能变化。不同 App 暴露的信息不同，未提供状态的应用无法自动识别。未提供命令行控制、AppleScript 接口或多组分屏配对。

## Build & use

Drag TabNest into Applications. Quit other grouping utilities before using it. Launch the menu bar app and grant Accessibility access only if you trust the build. Switching from ad hoc signing may require a fresh grant. Local builds are not notarized and may be blocked on other Macs.

Shift-drag a window by its title bar over another until a blue preview appears, or choose New Group from the menu bar. Drag tabs to reorder or detach. Option-drag to move the group. Right-click for names, colors, locking, saving and dissolving. The buttons after the tabs split the view, list tabs and add windows. The focused tab is brighter in dark mode and darker in light mode. Short tabs fit their titles. Drag blank bar space to move the group. Restore matches existing windows on the current desktop. Titles, app IDs, geometry and aliases are stored locally. No network, account, search or global hotkeys. Full screen, Spaces, nonstandard windows and minimum window sizes can interfere with alignment.

Quit the old copy before replacing it. Settings → Grouping controls the modifier and preview delay (0–1000 ms, default 150 ms). Settings → Tab Bar controls transparency (0% solid, 100% clear), tab height (26–42 pt) and maximum width (110–360 pt, default 200 pt). Use the steppers for precision. The bar uses a noninteractive backing behind native corners. Other applications still control their own frames, so fast movement and unusual window shapes can cause brief mismatches.

The deployment target is macOS 26.0 on Apple silicon (arm64). The blue preview follows the moving window by ID. Drag the pointer over the target and release when the preview appears. Open the installed app from Applications, never from the mounted disk image.

With the Swift toolchain and a compatible macOS SDK installed, run the following in the source folder. The integration test uses two temporary helper windows and requires Accessibility for the test process. The UI tests use a separate preferences suite. Cross-process tests require an unlocked desktop and are skipped if the session is locked or permission is unavailable.

默认使用登录钥匙串中的 `TabNest Local Code Signing` 签名。更新时请保留同一张证书和对应私钥。即使名称相同，新证书也会改变应用身份。找不到签名身份时构建会失败。其他开发者可以设置 `TABNEST_SIGN_IDENTITY` 为自己的签名身份。仅做临时测试时可用 `TABNEST_SIGN_IDENTITY=- bash build.sh`，此类构建更新后可能需要重新授权。

Keep the same certificate and private key across updates. The default identity is `TabNest Local Code Signing`. Set `TABNEST_SIGN_IDENTITY` to your own signing identity, or explicitly use `-` for a disposable ad hoc build.

    bash build.sh
    bash test.sh && ./build/Test
    bash build.sh dmg

Outputs are in build/. The app icon is drawn locally by Icon.swift. All source files and scripts are included in the source archive.
