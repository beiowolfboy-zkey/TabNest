# TabNest for Windows · 0.1.0 Preview 4

Windows 11 x64 测试版。使用普通用户权限。解压测试包后双击 **TabNest.exe**，无需另外安装 .NET。当前测试包未签名，尚未在 Windows 上实机验收。

## 第一次使用

1. 先打开两个应用主窗口，例如豆包和 ChatGPT。将两个窗口都还原到桌面，留出可以拖动的标题栏和一块可见的目标区域。
2. 启动 TabNest，勾选两个窗口，点击“创建分组”。也可以关掉选择窗口，按住 **Shift** 拖动其中一个应用的标题栏，让指针进入另一个窗口。等蓝框和“松开鼠标合并窗口”出现后松开鼠标，再松 Shift。默认预览延时为 150 毫秒。按 Esc 或提前松开 Shift 可取消。
3. 单击任务栏通知区域的 TabNest 图标可以再次选窗口。图标可能在折叠区里。右击图标可以查看分组、运行自检、解散分组或退出。关闭选窗界面后程序会继续在托盘运行。

## 标签与窗口

| 操作 | 结果 |
| --- | --- |
| 点击标签、任务栏按钮或使用 Alt+Tab | 切换到相应应用，当前标签颜色更深。 |
| 从资源管理器或浏览器拖文件、文字、图片、链接等内容经过标签 | 停留约 0.35 秒后自动切换到该标签，再把内容拖入窗口。 |
| 拖动标签 | 组内排序，拖到另一组的标签栏可转组，拖到栏外可拆出。 |
| 点击标签右侧的小箭头 | 单独移出该窗口，窗口保持打开。中键点击标签会向应用请求关闭窗口。 |
| 拖动原窗口标题栏、标签栏空白处，或按 Alt 拖动标签 | 整组移动。拖动窗口边缘可调整大小。 |
| 点击标签后面的分屏按钮 | 选择左右或上下分屏，再选第二个窗口。拖动中间的蓝色分隔条调整比例。 |
| 点击窗口列表或加号 | 查看组内窗口和管理菜单，或从其他可用窗口中添加。 |
| 点击原应用的最大化按钮 | 暂时隐藏标签栏，还原后显示。 |
| 双击标签或标签栏空白处 | 带着标签栏放大整组，再双击还原。 |
| 用 Windows 贴靠原应用窗口 | 整组进入目标区域并保留标签栏。请用原应用的标题栏或系统贴靠菜单触发。 |

## 设置、自动分组与恢复

右击托盘图标或标签，选择「设置…」。独立窗口默认显示「标签页栏」。滑块拖动时实时预览，刻度之间也能取值。上下箭头可逐单位微调，↶ 恢复该项默认值。DIP 是 Windows 逻辑像素，随显示器缩放。

| 页面 | 设置 | 范围 | 默认 |
| --- | --- | --- | --- |
| 标签页栏 | 透明度 | 0–100%，文字与图标保留 | 10% |
| 标签页栏 | 高度 | 26–42 DIP | 30 DIP |
| 标签页栏 | 最大宽度 | 110–360 DIP | 200 DIP |
| 分组 | 合并预览延时 | 0–1000 ms | 150 ms |
| 分组 | 自动分组最小窗口宽度 | 120–1200 DIP | 300 DIP |

- 「分组」可选择 Shift、Ctrl 或 Alt 拖移。「标签页栏」可切换系统色、浅色、深色、粗体标题和按钮位置。「颜色」设置新组配色。
- 「通用 → 开机启动」默认关闭。先将程序解压到固定位置，开启后仅当前用户登录 Windows 时启动。关闭「启动时显示选窗」可直接进入托盘。若移动程序，请在新位置关闭再开启此选项。若系统禁用了启动项，请在 Windows「设置 → 应用 → 启动」检查 TabNest。
- 在「同应用自动分组」勾选进程名，关闭选窗后生效。每 1.5 秒检查一次，跳过最小化、最大化和宽度不足设定值的窗口。两个同应用窗口可自动成组，后开的窗口可加入该组。解散后不会立即重新合并，出现新窗口或重启时可能重新成组。彻底停用请取消勾选。
- 右击标签可更改当前组配色或保存分组。退出前需手动保存。重新打开相应应用并还原窗口，在托盘「已保存的分组」选择恢复或删除。恢复保留标签顺序、当前项、位置、分屏方向、比例和配色。不会启动应用或打开文档。
- 按进程名匹配，每个应用的可用未分组窗口数须与保存时一致。同应用多个窗口按桌面前后顺序匹配，无法保证对应原文档。设置和记录保存在 `%LOCALAPPDATA%\TabNest\settings.json`，不记录标题。
- 非当前标签的窗口标题发生变化时会显示红点，切换到该标签后清除。应用没有把消息或任务状态写入窗口标题时无法识别。

## Windows 自检

右击托盘图标，选择“窗口联动自检…”。自检会启动两个临时窗口，检查跨进程定位、分屏、调整比例、放大、还原和拆分。请让它们在已解锁的桌面上运行到结束。自检还会用临时注册表项验证开机启动的写入与删除，不改动实际启动项。也可从命令行运行 `TabNest.exe --check`。

自检报告写到 `%LOCALAPPDATA%\TabNest\SelfCheck.txt`。遇到启动错误时检查同一目录的 `last-error.txt`。双向拖拽、真实应用的兼容性及多显示器行为还需按 [CHECKLIST.md](CHECKLIST.md) 验证。

## 本版边界

- 当前版本适用于普通可调整大小的应用主窗口。最小化、置顶、受限权限、特殊浮窗及不支持外部调整的窗口可能无法加入。应用有独立对话框时先处理对话框。
- 组内窗口仍由原程序管理。应用最小尺寸、不同缩放比例和系统贴靠组的分隔线联动可能影响布局。空间不足时会尝试退出组内分屏。
- 窗口标题仅在本机用于识别与显示。本版无账号、网络服务、全局快捷键或搜索功能。退出后保持原应用打开，窗口位置可能保留在最后一次分组布局。

## 从源码构建

使用 .NET 10 SDK，在包含 `TabNest.slnx` 的目录执行以下命令。测试版使用 .NET SDK 10.0.405 构建。

```sh
dotnet build TabNest.slnx -c Release -warnaserror
dotnet run --project Tests/TabNest.Tests.csproj -c Release
dotnet publish TabNest/TabNest.csproj -c Release -r win-x64 -p:PublishProfile=Preview -p:DebugType=none -o artifacts
```

在 Windows 11 x64 上运行 `artifacts\TabNest.exe`。Core 和 Tests 可在 Mac 上运行。交叉编译可生成测试程序，Windows 专属界面和进程间控制需要在 Windows 上运行。重新分发时保留运行时所附的许可证和第三方声明。

## Quick start

Extract the ZIP on Windows 11 x64 and open **TabNest.exe** as a regular user. Select two restored windows or Shift-drag a title bar over another window and release on the blue preview. Use the tray icon to create another group, run window checks or quit. Double-click the strip to expand a group. Native maximize hides the strip until restored. Drag tabs to reorder, move to another strip or detach. Right-click a tab to save a group or change its color. Restore from the tray after reopening the same number of windows per app. Right-click the tray icon or a tab and choose Settings for appearance, grouping rules and sliders with single-unit adjustments.
