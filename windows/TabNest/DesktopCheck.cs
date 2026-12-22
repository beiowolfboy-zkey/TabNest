using System.Diagnostics;
using System.IO;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Threading;
using static TabNest.UI;

namespace TabNest;

// An opt-in integration check for a real interactive Windows desktop. The
// controller only operates on windows belonging to its own new child process.
internal static class DesktopCheck
{
    public static int Run(bool host)
    {
        var app = new Application();
        if (host)
        {
            app.ShutdownMode = ShutdownMode.OnLastWindowClose;
            foreach (string suffix in new[] { "A", "B" })
            {
                var w = new Window
                {
                    Title = "TabNest check " + suffix,
                    Width = 730,
                    Height = 455,
                    MinWidth = 140,
                    MinHeight = 110,
                    WindowStartupLocation = WindowStartupLocation.CenterScreen,
                    Icon = Logo,
                    Background = Paint(0xfff3f7fd),
                    Content = new TextBlock
                    {
                        Text = T("TabNest 自检窗口  ", "TabNest test window  ") + suffix,
                        FontFamily = UI.Font,
                        FontSize = 22,
                        Foreground = Paint(0xff285899),
                        VerticalAlignment = VerticalAlignment.Center,
                        HorizontalAlignment = HorizontalAlignment.Center
                    }
                };
                w.Show();
            }
            var timeout = new DispatcherTimer { Interval = TimeSpan.FromSeconds(40) };
            timeout.Tick += (_, _) => app.Shutdown();
            timeout.Start();
        }
        else
        {
            app.ShutdownMode = ShutdownMode.OnExplicitShutdown;
            app.Startup += async (_, _) =>
            {
                var result = new List<string>();
                int code = 0;
                try { await Exercise(result); }
                catch (Exception e) { code = 1; result.Add("FAIL  " + e.GetBaseException().Message); }
                string message = string.Join(Environment.NewLine, result);
                try
                {
                    var dir = Directory.CreateDirectory(Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "TabNest"));
                    string path = Path.Combine(dir.FullName, "SelfCheck.txt");
                    File.WriteAllText(path, message);
                    message += "\n\n" + path;
                }
                catch (Exception ex) when (ex is IOException or UnauthorizedAccessException) { }
                MessageBox.Show(message, "TabNest · " + (code == 0 ? T("自检通过", "Passed") : T("自检未通过", "Check failed")),
                    MessageBoxButton.OK, code == 0 ? MessageBoxImage.Information : MessageBoxImage.Warning);
                app.Shutdown(code);
            };
        }
        return app.Run();
    }

    static async Task Exercise(List<string> log)
    {
        string testKey = $@"Software\TabNestCheck-{Guid.NewGuid():N}";
        using (var key = Microsoft.Win32.Registry.CurrentUser.CreateSubKey(testKey))
        {
            try
            {
                LoginStart.Write(key, true);
                if (key.GetValue("TabNest") as string != $"\"{Environment.ProcessPath}\"")
                    throw new InvalidOperationException("Startup command mismatch");
                LoginStart.Write(key, false);
                if (key.GetValue("TabNest") != null) throw new InvalidOperationException("Startup entry still present");
                log.Add("PASS  " + T("开机启动项读写（临时键）", "Startup entry (temporary key)"));
            }
            finally { Microsoft.Win32.Registry.CurrentUser.DeleteSubKey(testKey); }
        }
        using var child = Process.Start(new ProcessStartInfo(Environment.ProcessPath!, "--check-host")
        { UseShellExecute = false }) ?? throw new InvalidOperationException("Test host did not start.");
        var ids = Array.Empty<WindowId>();
        using var desk = new Desktop(message => log.Add(message), monitor: false);
        async Task Verify(string name, Func<bool> check, int timeout = 3000)
        {
            long end = Environment.TickCount64 + timeout;
            while (!check())
            {
                if (Environment.TickCount64 >= end) throw new TimeoutException(name);
                await Task.Delay(65);
            }
            log.Add("PASS  " + name);
        }

        try
        {
            await Verify(T("识别两个独立窗口", "Discover two windows"), () =>
            {
                if (child.HasExited) throw new InvalidOperationException("Test host exited.");
                ids = Native.Windows().Where(w => w.Process == child.Id).ToArray();
                return ids.Length == 2;
            }, 10000);
            var a = ids[0]; var b = ids[1];
            desk.Join(b, a);
            var g = desk.Owner(a) ?? throw new InvalidOperationException("Unable to group test windows.");
            bool Aligned(WindowId t, Box dest) => Native.Frame(t.Handle).Near(dest, 3);
            bool BarAt(Box target) => g.StripVisible && Math.Abs(g.StripFrame.Y - target.Y) <= 2 &&
                Math.Abs(g.StripFrame.X - target.X) <= 2 && Math.Abs(g.StripFrame.W - target.W) <= 2;
            await Verify(T("合并和标签栏对齐", "Group and align strip"),
                () => Aligned(a, g.Parts.Main) && Aligned(b, g.Parts.Main) && BarAt(g.Parts.Strip));
            g.Pair(b, Axis.Across);
            await Verify(T("左右分屏", "Side by side"), () => Aligned(a, g.Parts.Main) && Aligned(b, g.Parts.Other));
            g.Divide(new Pixel(g.Parts.Main.X + g.Parts.Strip.W / 3, g.Parts.Main.Y));
            g.Settle();
            await Verify(T("调整分隔条", "Move divider"), () => g.Model.Ratio < .4 && Aligned(a, g.Parts.Main) && Aligned(b, g.Parts.Other));
            g.Pair(b, Axis.Down);
            await Verify(T("上下分屏", "Stack vertically"), () => Aligned(a, g.Parts.Main) && Aligned(b, g.Parts.Other));
            g.Unpair();
            var before = g.Model.Outer;
            g.Zoom();
            await Verify(T("整组放大", "Expand group"), () => BarAt(g.Parts.Strip) && Aligned(a, g.Parts.Main));
            g.Zoom();
            await Verify(T("恢复布局", "Restore group"), () => g.Model.Outer == before && Aligned(a, g.Parts.Main));
            Native.Maximize(a);
            await Verify(T("原生最大化时隐藏标签栏", "Hide on native maximize"), () =>
            {
                g.Poll(Native.GetForegroundWindow(), false, Environment.TickCount64);
                return Native.IsZoomed(a.Handle) && !g.StripVisible;
            });
            Native.Restore(a);
            await Verify(T("还原时显示标签栏", "Show after restore"), () =>
            {
                g.Poll(Native.GetForegroundWindow(), false, Environment.TickCount64);
                return !Native.IsZoomed(a.Handle) && BarAt(g.Parts.Strip);
            });
            g.Remove(b, user: true);
            await Verify(T("移出后两个窗口仍打开", "Detach keeps both windows open"),
                () => desk.Sessions.Count == 0 && Native.Visible(a) && Native.Visible(b));
        }
        finally
        {
            desk.DissolveAll();
            foreach (var t in ids)
                if (!child.HasExited && t.Process == child.Id) Native.RequestClose(t);
        }
    }
}
