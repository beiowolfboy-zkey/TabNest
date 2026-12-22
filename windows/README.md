# TabNest for Windows · 0.1.0 Preview 1

Windows 11 x64 核心测试版。使用普通用户权限。解压测试包后双击 **TabNest.exe**，无需另外安装 .NET。当前测试包未签名，尚未在 Windows 上实机验收。

## 第一次使用

1. 先打开两个应用主窗口，例如豆包和 ChatGPT。将两个窗口都还原到桌面，留出可以拖动的标题栏和一块可见的目标区域。
2. 启动 TabNest，勾选两个窗口，点击“创建分组”。也可以关掉选择窗口，按住 **Shift** 拖动其中一个应用的标题栏，让指针进入另一个窗口。等蓝框和“松开鼠标合并窗口”出现后松开鼠标，再松 Shift。预览延时为 150 毫秒。按 Esc 或提前松开 Shift 可取消。
3. 单击任务栏通知区域的 TabNest 图标可以再次选窗口。图标可能在折叠区里。右击图标可以查看分组、运行自检、解散分组或退出。关闭选窗界面后程序会继续在托盘运行。

## 标签与窗口

| 操作 | 结果 |
| --- | --- |
| 点击标签、任务栏按钮或使用 Alt+Tab | 切换到相应应用，当前标签颜色更深。 |
| 拖动标签 | 组内排序，拖到另一组的标签栏可转组，拖到栏外可拆出。 |
| 点击标签右侧的小箭头 | 单独移出该窗口，窗口保持打开。中键点击标签会向应用请求关闭窗口。 |
| 拖动原窗口标题栏、标签栏空白处，或按 Alt 拖动标签 | 整组移动。拖动窗口边缘可调整大小。 |
| 点击标签后面的分屏按钮 | 选择左右或上下分屏，再选第二个窗口。拖动中间的蓝色分隔条调整比例。 |
| 点击窗口列表或加号 | 查看组内窗口和管理菜单，或从其他可用窗口中添加。 |
| 点击原应用的最大化按钮 | 暂时隐藏标签栏，还原后显示。 |
| 双击标签或标签栏空白处 | 带着标签栏放大整组，再双击还原。 |
| 用 Windows 贴靠原应用窗口 | 整组进入目标区域并保留标签栏。请用原应用的标题栏或系统贴靠菜单触发。 |

## Windows 自检

右击托盘图标，选择“窗口联动自检…”。自检会启动两个临时窗口，检查跨进程定位、分屏、调整比例、放大、还原和拆分。请让它们在已解锁的桌面上运行到结束。自检只操作这两个测试窗口。也可从命令行运行 `TabNest.exe --check`。

自检报告写到 `%LOCALAPPDATA%\TabNest\SelfCheck.txt`。遇到启动错误时检查同一目录的 `last-error.txt`。双向拖拽、真实应用的兼容性及多显示器行为还需按 [CHECKLIST.md](CHECKLIST.md) 验证。

## 本版边界

- 当前版本适用于普通可调整大小的应用主窗口。最小化、置顶、受限权限、特殊浮窗及不支持外部调整的窗口可能无法加入。应用有独立对话框时先处理对话框。
- 组内窗口仍由原程序管理。应用最小尺寸、不同缩放比例和系统贴靠组的分隔线联动可能影响布局。空间不足时会尝试退出组内分屏。
- 窗口标题仅在本机用于识别与显示。本版无账号、网络服务、全局快捷键或搜索功能。退出后保持原应用打开，窗口位置可能保留在最后一次分组布局。
- 此阶段没有持久化分组、自动分组、外观设置、角标或登录启动功能。关闭 TabNest 后需重新建组。

## 从源码构建

使用 .NET 10 SDK，在包含 `TabNest.slnx` 的目录执行以下命令。测试版使用 .NET SDK 10.0.405 构建。

```sh
dotnet build TabNest.slnx -c Release -warnaserror
dotnet run --project Tests/TabNest.Tests.csproj -c Release
dotnet publish TabNest/TabNest.csproj -c Release -r win-x64 -p:PublishProfile=Preview -p:DebugType=none -o artifacts
```

在 Windows 11 x64 上运行 `artifacts\TabNest.exe`。Core 和 Tests 可在 Mac 上运行。交叉编译可生成测试程序，Windows 专属界面和进程间控制需要在 Windows 上运行。重新分发时保留运行时所附的许可证和第三方声明。

## Quick start

Extract the ZIP on Windows 11 x64 and open **TabNest.exe** as a regular user. Select two restored windows or Shift-drag a title bar over another window and release on the blue preview. Use the tray icon to create another group, run window checks or quit. Double-click the strip to expand a group. Native maximize hides the strip until restored. Drag tabs to reorder, move to another strip or detach. Groups last for this session only.
