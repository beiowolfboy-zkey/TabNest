using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Media;
using static TabNest.UI;

namespace TabNest;

public partial class SettingsWindow : Window
{
    readonly Desktop desk;
    Preferences Options => desk.Options;
    readonly string[] pages = [T("使用方法", "How to use"), T("通用", "General"), T("分组", "Grouping"),
        T("标签页栏", "Tab bar"), T("已保存的组", "Saved groups"), T("颜色", "Colors"), T("关于", "About")];

    internal SettingsWindow(Desktop desktop)
    {
        desk = desktop;
        InitializeComponent();
        Title = T("TabNest 设置", "TabNest Settings");
        Icon = Logo;
        Nav.ItemsSource = pages;
        Nav.SelectionChanged += (_, _) => RenderPage();
    }

    public void Open(int? page)
    {
        int target = page ?? (Nav.SelectedIndex < 0 ? 3 : Nav.SelectedIndex);
        if (target == Nav.SelectedIndex) RenderPage();
        else Nav.SelectedIndex = target;
        if (WindowState == WindowState.Minimized) WindowState = WindowState.Normal;
        Show();
        Activate();
    }

    static TextBlock Label(string text) => new()
    {
        Text = text, TextWrapping = TextWrapping.Wrap, VerticalAlignment = VerticalAlignment.Center
    };

    void Card(UIElement content) => Body.Children.Add(new Border
    {
        Child = content, Padding = new Thickness(16, 11, 16, 11), Margin = new Thickness(0, 0, 0, 8),
        Background = Brushes.White, BorderBrush = Paint(0xffe1e6ee), BorderThickness = new Thickness(1),
        CornerRadius = new CornerRadius(9)
    });

    static DockPanel Row(string name, params UIElement[] controls)
    {
        var row = new DockPanel();
        foreach (var control in controls.Reverse())
        {
            DockPanel.SetDock(control, Dock.Right);
            row.Children.Add(control);
        }
        row.Children.Add(Label(name));
        return row;
    }

    static Button ActionButton(string name, Action click)
    {
        var button = new Button { Content = name };
        button.Click += (_, _) => click();
        return button;
    }

    void Choose(string name, string[] labels, int index, Func<int, Preferences> change)
    {
        var combo = new ComboBox { ItemsSource = labels, SelectedIndex = index, MinWidth = 152, Padding = new Thickness(7, 4, 7, 4) };
        AutomationProperties.SetName(combo, name);
        combo.SelectionChanged += (_, e) =>
        {
            e.Handled = true;
            if (!desk.Update(change(combo.SelectedIndex))) RenderPage();
        };
        Card(Row(name, combo));
    }

    CheckBox Toggle(string name, bool value, Action<bool> change)
    {
        var box = new CheckBox { Content = Label(name), IsChecked = value, Margin = new Thickness(0, 4, 0, 4) };
        box.Click += (_, _) => change(box.IsChecked == true);
        return box;
    }

    void Scale(string name, string unit, int min, int max, int tick, int standard, int value, Func<int, Preferences> change)
    {
        var slider = new Slider
        {
            Minimum = min, Maximum = max, Value = value, TickFrequency = tick, TickPlacement = TickPlacement.BottomRight,
            SmallChange = 1, LargeChange = tick, IsMoveToPointEnabled = true, Margin = new Thickness(0, 6, 0, 0)
        };
        AutomationProperties.SetName(slider, name);
        var number = Label(value + unit);
        number.Width = 78;
        number.TextAlignment = TextAlignment.Center;
        var reset = ActionButton("↶", () => slider.Value = standard);
        reset.ToolTip = T("还原为 ", "Reset to ") + standard + unit;
        AutomationProperties.SetName(reset, name + " " + reset.ToolTip);
        var arrows = new StackPanel();
        foreach (int step in new[] { 1, -1 })
        {
            var button = new RepeatButton { Content = step > 0 ? "▲" : "▼", FontSize = 8, Width = 26, Height = 15 };
            AutomationProperties.SetName(button, name + (step > 0 ? " +1" : " −1"));
            button.Click += (_, _) => slider.Value = Math.Round(slider.Value) + step;
            arrows.Children.Add(button);
        }
        // Preview each movement but persist only once per drag.
        int committed = value;
        slider.AddHandler(LostMouseCaptureEvent, new System.Windows.Input.MouseEventHandler((_, _) =>
        {
            if (committed == value) return;
            if (desk.Update(Options)) committed = value;
            else
            {
                value = committed;
                desk.Update(change(value), preview: true);
                slider.Value = value;
                number.Text = value + unit;
            }
        }), handledEventsToo: true);
        slider.ValueChanged += (_, _) =>
        {
            int next = (int)Math.Round(slider.Value);
            if (next == value) return;
            bool dragging = slider.IsMouseCaptureWithin;
            if (!desk.Update(change(next), preview: dragging)) { slider.Value = value; return; }
            if (!dragging) committed = next;
            value = next;
            number.Text = next + unit;
        };
        var labels = new Grid();
        foreach (var (position, n) in new[] { (HorizontalAlignment.Left, min),
            (HorizontalAlignment.Center, (min + max) / 2), (HorizontalAlignment.Right, max) })
        {
            var mark = Label(n + unit);
            mark.FontSize = 12;
            mark.HorizontalAlignment = position;
            mark.Foreground = Paint(0xff53657c);
            labels.Children.Add(mark);
        }
        var panel = new StackPanel();
        panel.Children.Add(Row(name, reset, number, arrows));
        panel.Children.Add(slider);
        panel.Children.Add(labels);
        Card(panel);
    }

    void LoginOption()
    {
        try
        {
            string? entry = LoginStart.Read();
            Card(Toggle(T("开机启动（登录 Windows 时）", "Launch at Windows sign-in"), entry != null, enabled =>
            {
                try { LoginStart.Set(enabled); }
                catch (Exception e) when (e is System.IO.IOException or UnauthorizedAccessException or System.Security.SecurityException)
                {
                    MessageBox.Show(this, T("无法更改开机启动。", "Cannot change startup settings.") + "\n" + e.Message,
                        "TabNest", MessageBoxButton.OK, MessageBoxImage.Warning);
                }
                RenderPage();
            }));
            if (entry != null && !string.Equals(entry, LoginStart.Command, StringComparison.OrdinalIgnoreCase))
                Card(Label(T("启动项指向其他路径。关闭后重新开启可改为当前程序。",
                    "The startup path differs. Turn this off and on to use the current executable.")));
        }
        catch (Exception e) when (e is System.IO.IOException or UnauthorizedAccessException or System.Security.SecurityException)
        {
            Card(Label(T("无法读取开机启动设置。", "Cannot read startup settings.") + " " + e.Message));
        }
    }

    void RenderPage()
    {
        Body.Children.Clear();
        Scroll.ScrollToTop();
        Heading.Text = pages[Nav.SelectedIndex];
        switch (Nav.SelectedIndex)
        {
            case 0:
                Card(Label(T($"按住 {desk.ModifierName} 拖动应用标题栏，出现蓝色预览后松开鼠标。单击托盘图标也可选窗建组。",
                    $"Hold {desk.ModifierName} and drag a title bar. Release on the blue preview, or click the tray icon to pick windows.")));
                Card(Label(T("拖动标签排序，拖出标签栏可拆出窗口。双击标签栏可整组放大或还原。点击分屏按钮选择方向和另一个窗口，拖动分隔条调整比例。",
                    "Drag tabs to reorder or detach. Double-click the bar to expand or restore. Use Split view to choose a second window and drag the divider to resize.")));
                Card(Label(T("右击标签保存分组或修改配色。解散分组和退出程序都会保留应用窗口。",
                    "Right-click a tab to save or recolor a group. Ungrouping and quitting keep applications open.")));
                break;
            case 1:
                LoginOption();
                Card(Toggle(T("启动时显示选窗", "Show picker on startup"), Options.ShowPicker,
                    v => Apply(Options with { ShowPicker = v })));
                break;
            case 2:
                Choose(T("拖移修饰键", "Drag modifier"), Desktop.Modifiers, Options.Modifier, i => Options with { Modifier = i });
                Scale(T("合并预览延时", "Preview delay"), " ms", 0, 1000, 100, 150, Options.Delay, v => Options with { Delay = v });
                Scale(T("自动分组最小窗口宽度", "Minimum auto-group width"), " DIP", 120, 1200, 90, 300, Options.AutoWidth, v => Options with { AutoWidth = v });
                var apps = new StackPanel();
                apps.Children.Add(Row(T("同应用自动分组", "Auto-group by app"), ActionButton(T("刷新", "Refresh"), RenderPage)));
                foreach (var app in desk.Apps())
                    apps.Children.Add(Toggle(app, Options.AutoApps.Contains(app, StringComparer.OrdinalIgnoreCase),
                        enabled => { if (!desk.Toggle(app, enabled)) RenderPage(); }));
                Card(apps);
                break;
            case 3:
                Choose(T("外观", "Appearance"), [T("跟随系统", "System"), T("浅色", "Light"), T("深色", "Dark")],
                    (int)Options.Theme, i => Options with { Theme = (Theme)i });
                Scale(T("标签页栏透明度", "Bar transparency"), "%", 0, 100, 10, 10, Options.Transparency, v => Options with { Transparency = v });
                Scale(T("标签页大小", "Tab height"), " DIP", 26, 42, 1, 30, Options.TabHeight, v => Options with { TabHeight = v });
                Scale(T("标签最大宽度", "Maximum tab width"), " DIP", 110, 360, 25, 200, Options.MaxWidth, v => Options with { MaxWidth = v });
                Card(Toggle(T("以粗体显示标签页标题", "Bold tab titles"), Options.Bold, v => Apply(Options with { Bold = v })));
                Choose(T("按钮位置", "Button position"), [T("紧跟标签页", "After tabs"), T("靠右", "Right edge")],
                    Options.ButtonsRight ? 1 : 0, i => Options with { ButtonsRight = i == 1 });
                break;
            case 4:
                Card(Label(T("右击标签保存分组。恢复前请打开相同数量的未分组应用窗口。", "Right-click a tab to save. Open the same number of ungrouped windows per app before restoring.")));
                foreach (var group in Options.Saved)
                    Card(Row(string.Join(" + ", group.Apps), ActionButton(T("恢复", "Restore"), () => desk.Restore(group)),
                        ActionButton(T("删除", "Delete"), () =>
                        {
                            desk.Update(Options with { Saved = Options.Saved.Where(g => g != group).ToArray() });
                            RenderPage();
                        })));
                break;
            case 5:
                Choose(T("新分组配色", "New group color"), Enum.GetValues<Tint>().Select(ColorName).ToArray(),
                    (int)Options.Color, i => Options with { Color = (Tint)i });
                Card(Label(T("右击标签可单独更改当前组配色。", "Right-click a tab to change its group color.")));
                break;
            case 6:
                Card(Label("TabNest for Windows · 0.1.0 Preview 4\nWindows 11 x64"));
                break;
        }
    }

    void Apply(Preferences value)
    {
        if (!desk.Update(value)) RenderPage();
    }
}
