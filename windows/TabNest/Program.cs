using System.IO;
using System.Threading;
using System.Windows;
using Forms = System.Windows.Forms;
using static TabNest.UI;

namespace TabNest;

internal static class Program
{
    [STAThread]
    public static int Main(string[] args)
    {
        Forms.Application.SetHighDpiMode(Forms.HighDpiMode.PerMonitorV2);
        Forms.Application.EnableVisualStyles();
        if (!OperatingSystem.IsWindowsVersionAtLeast(10, 0, 22000))
        {
            MessageBox.Show(T("需要 Windows 11 x64。", "Windows 11 x64 is required."), "TabNest");
            return 1;
        }
        if (args is ["--check-host"] or ["--check"])
            return DesktopCheck.Run(args[0] == "--check-host");
        using var instance = new Mutex(true, @"Local\TabNest.Windows.Desktop", out bool created);
        if (!created)
        {
            MessageBox.Show(T("TabNest 正在运行。请单击任务栏通知区域的 TabNest 图标。", "TabNest is already running. Click its icon in the notification area."), "TabNest");
            return 0;
        }
        var app = new Application { ShutdownMode = ShutdownMode.OnExplicitShutdown };
        try
        {
            using var tray = new Tray(app);
            return app.Run();
        }
        catch (Exception e)
        {
            Report(e);
            return 1;
        }
    }

    static void Report(Exception exception)
    {
        string info = exception.GetBaseException().Message;
        try
        {
            var dir = Directory.CreateDirectory(Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "TabNest"));
            var file = Path.Combine(dir.FullName, "last-error.txt");
            File.WriteAllText(file, exception.ToString());
            info += "\n\n" + file;
        }
        catch (IOException) { }
        catch (UnauthorizedAccessException) { }
        MessageBox.Show(info, "TabNest", MessageBoxButton.OK, MessageBoxImage.Error);
    }
}

internal sealed class Tray : IDisposable
{
    readonly Forms.NotifyIcon icon;
    readonly Forms.ContextMenuStrip menu = new();
    readonly System.Drawing.Icon logo;
    readonly Desktop desktop;
    readonly Application app;
    public Tray(Application application)
    {
        app = application;
        using var stream = Application.GetResourceStream(new Uri("TabNest.ico", UriKind.Relative)).Stream;
        logo = new System.Drawing.Icon(stream, 32, 32);
        icon = new Forms.NotifyIcon { Icon = logo, Text = "TabNest", ContextMenuStrip = menu, Visible = true };
        desktop = new Desktop(msg => icon.ShowBalloonTip(3500, "TabNest", msg, Forms.ToolTipIcon.Info));
        icon.MouseClick += (_, e) => { if (e.Button == Forms.MouseButtons.Left) desktop.Pick(); };
        menu.Opening += (_, e) => { Rebuild(); e.Cancel = false; };
        app.Startup += (_, _) => { if (desktop.Options.ShowPicker) desktop.Pick(); };
    }

    void Rebuild()
    {
        var previous = menu.Items.Cast<Forms.ToolStripItem>().ToArray();
        menu.Items.Clear();
        foreach (var item in previous) item.Dispose();
        void Add(string text, Action action) => menu.Items.Add(text, null, (_, _) => action());
        Add(T("新建分组…", "New group…"), () => desktop.Pick());
        foreach (var group in desktop.Sessions)
        {
            var item = new Forms.ToolStripMenuItem(group.Label.Replace("&", "&&"));
            foreach (var t in group.Model.Tabs)
            {
                var name = group.Name(t);
                var row = item.DropDownItems.Add((name.Length > 52 ? name[..51] + "…" : name).Replace("&", "&&"), null, (_, _) => group.Choose(t));
                ((Forms.ToolStripMenuItem)row).Checked = group.Model.Active == t;
            }
            item.DropDownItems.Add(new Forms.ToolStripSeparator());
            item.DropDownItems.Add(T("解散分组", "Ungroup"), null, (_, _) => group.Dissolve());
            menu.Items.Add(item);
        }
        if (desktop.Sessions.Count > 0) Add(T("解散全部分组", "Ungroup all"), desktop.DissolveAll);
        menu.Items.Add(new Forms.ToolStripSeparator());
        Add(T("设置…", "Settings…"), () => desktop.ShowSettings());
        Add(T("已保存的组…", "Saved groups…"), () => desktop.ShowSettings(4));
        Add(T("窗口联动自检…", "Run window checks…"), () =>
            System.Diagnostics.Process.Start(new System.Diagnostics.ProcessStartInfo(Environment.ProcessPath!, "--check") { UseShellExecute = false }));
        Add(T("使用方法", "How to use"), () => desktop.ShowSettings(0));
        Add(T("退出 TabNest", "Quit TabNest"), () => app.Dispatcher.BeginInvoke(new Action(() =>
        {
            desktop.Dispose();
            app.Shutdown();
        })));
    }

    public void Dispose()
    {
        icon.Visible = false;
        desktop.Dispose();
        icon.Dispose();
        menu.Dispose();
        logo.Dispose();
    }
}
