global using System;
global using System.Collections.Generic;
global using System.Linq;
global using TabNest.Core;
using System.Runtime.InteropServices;
using System.Text;
using System.Windows;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Media.Imaging;

namespace TabNest;

internal static class Native
{
    const string User = "user32.dll";
    const uint NoSize = 1, NoMove = 2, NoZOrder = 4, NoActivate = 16, NoOwner = 512, Async = 0x4000;
    const int ExStyle = -20;
    const long Tool = 0x80, Topmost = 8, AppWindow = 0x40000;
    public const uint MoveStart = 0xA, MoveEnd = 0xB, Foreground = 3, Location = 0x800B;

    [StructLayout(LayoutKind.Sequential)]
    internal struct Rect
    {
        public int Left, Top, Right, Bottom;
        public readonly Box Box => new(Left, Top, Right - Left, Bottom - Top);
        public Rect(Box b) { Left = b.X; Top = b.Y; Right = b.Right; Bottom = b.Bottom; }
    }

    [StructLayout(LayoutKind.Sequential)]
    struct MonitorInfo { public int Size; public Rect Monitor, Work; public uint Flags; }
    [StructLayout(LayoutKind.Sequential)]
    internal struct Point { public int X, Y; }

    internal delegate bool Enumeration(nint hwnd, nint data);
    internal delegate void EventProc(nint hook, uint kind, nint window, int obj, int child, uint thread, uint timestamp);
    [DllImport(User)] internal static extern nint SetWinEventHook(uint first, uint last, nint dll, EventProc callback, uint process, uint thread, uint flags);
    [DllImport(User)] internal static extern bool UnhookWinEvent(nint hook);
    [DllImport(User)] static extern bool EnumWindows(Enumeration callback, nint data);
    [DllImport(User)] static extern uint GetWindowThreadProcessId(nint hwnd, out uint process);
    [DllImport(User)] static extern bool GetCursorPos(out Point pt);
    [DllImport(User)] static extern short GetAsyncKeyState(int key);
    [DllImport(User)] static extern int GetSystemMetrics(int metric);
    [DllImport(User)] static extern nint GetAncestor(nint hwnd, uint kind);
    [DllImport(User)] static extern nint WindowFromPoint(Point point);
    [DllImport(User)] static extern nint GetWindow(nint hwnd, uint kind);
    [DllImport(User)] internal static extern nint GetForegroundWindow();
    [DllImport(User)] static extern bool SetForegroundWindow(nint hwnd);
    [DllImport(User)] internal static extern bool IsWindowVisible(nint hwnd);
    [DllImport(User)] internal static extern bool IsIconic(nint hwnd);
    [DllImport(User)] internal static extern bool IsZoomed(nint hwnd);
    [DllImport(User)] internal static extern bool IsWindowArranged(nint hwnd);
    [DllImport(User)] static extern bool IsWindowEnabled(nint hwnd);
    [DllImport(User)] static extern bool IsHungAppWindow(nint hwnd);
    [DllImport(User)] static extern bool GetWindowRect(nint hwnd, out Rect rect);
    [DllImport(User)] static extern nint GetWindowLongPtrW(nint hwnd, int index);
    [DllImport(User)] static extern nint SetWindowLongPtrW(nint hwnd, int index, nint value);
    [DllImport(User)] static extern nint GetClassLongPtrW(nint hwnd, int index);
    [DllImport(User, CharSet = CharSet.Unicode)] static extern int GetClassNameW(nint hwnd, StringBuilder name, int length);
    [DllImport(User, CharSet = CharSet.Unicode)] static extern int GetWindowTextW(nint hwnd, StringBuilder name, int length);
    [DllImport(User, SetLastError = true)] static extern bool SetWindowPos(nint hwnd, nint after, int x, int y, int w, int h, uint flags);
    [DllImport(User)] static extern bool ShowWindowAsync(nint hwnd, int cmd);
    [DllImport(User)] static extern bool PostMessageW(nint hwnd, uint msg, nint w, nint l);
    [DllImport(User)] static extern nint SendMessageTimeoutW(nint hwnd, uint msg, nint w, nint l, uint flags, uint ms, out nint result);
    [DllImport(User)] static extern nint MonitorFromRect(ref Rect rect, uint flags);
    [DllImport(User)] static extern bool GetMonitorInfoW(nint monitor, ref MonitorInfo info);
    [DllImport("shcore.dll")] static extern int GetDpiForMonitor(nint monitor, int kind, out uint x, out uint y);
    [DllImport("dwmapi.dll")] static extern int DwmGetWindowAttribute(nint hwnd, uint attr, out Rect value, int length);
    [DllImport("dwmapi.dll")] static extern int DwmGetWindowAttribute(nint hwnd, uint attr, out int value, int length);
    [DllImport("kernel32.dll")] static extern nint OpenProcess(uint access, bool inherit, uint pid);
    [DllImport("kernel32.dll")] static extern bool CloseHandle(nint handle);
    [DllImport("advapi32.dll")] static extern bool OpenProcessToken(nint process, uint access, out nint token);
    [DllImport("advapi32.dll")] static extern bool GetTokenInformation(nint token, int kind, out int elevation, int size, out int count);

    public static bool Down(int key) => (GetAsyncKeyState(key) & 0x8000) != 0;
    public static bool MouseDown => Down(GetSystemMetrics(23) == 0 ? 1 : 2);
    public static Pixel CursorPos => GetCursorPos(out var p) ? new(p.X, p.Y) : default;
    public static nint RootUnderMouse()
    {
        if (!GetCursorPos(out var p)) return 0;
        return GetAncestor(WindowFromPoint(p), 2);
    }

    public static WindowId Id(nint hwnd)
    {
        if (hwnd == 0 || GetWindowThreadProcessId(hwnd, out uint pid) == 0) return default;
        return new(hwnd, pid);
    }
    public static bool Alive(WindowId id) => id.Valid && Id(id.Handle) == id;
    public static bool Ours(nint hwnd) => Id(hwnd).Process == Environment.ProcessId;
    public static bool Cloaked(nint hwnd) =>
        DwmGetWindowAttribute(hwnd, 14, out int cloak, 4) == 0 && cloak != 0;
    public static bool Visible(WindowId id) => Alive(id) && IsWindowVisible(id.Handle) && !IsIconic(id.Handle) && !Cloaked(id.Handle);
    public static string Title(nint hwnd)
    {
        var sb = new StringBuilder(512);
        GetWindowTextW(hwnd, sb, sb.Capacity);
        return sb.ToString().ReplaceLineEndings(" ").Trim();
    }
    public static Box Frame(nint hwnd)
    {
        if (DwmGetWindowAttribute(hwnd, 9, out Rect r, 16) == 0 && r.Box.Valid) return r.Box;
        return GetWindowRect(hwnd, out r) ? r.Box : default;
    }
    public static Box ActualBounds(nint hwnd) => GetWindowRect(hwnd, out var raw) ? raw.Box : default;
    public static ScreenBox Screen(Box frame)
    {
        var rc = new Rect(frame);
        var mon = MonitorFromRect(ref rc, 2);
        var i = new MonitorInfo { Size = Marshal.SizeOf<MonitorInfo>() };
        if (GetMonitorInfoW(mon, ref i) && i.Work.Box.Valid)
        {
            int dpi = GetDpiForMonitor(mon, 0, out uint d, out _) == 0 ? Math.Clamp((int)d, 72, 768) : 96;
            return new(i.Work.Box, i.Monitor.Box, dpi);
        }
        var fallback = new Box(0, 0, Math.Max(1, GetSystemMetrics(0)), Math.Max(1, GetSystemMetrics(1)));
        return new(fallback, fallback, 96);
    }

    public static bool Eligible(WindowId id)
    {
        var h = id.Handle;
        if (!id.Valid || id.Process == Environment.ProcessId || !Visible(id) ||
            !IsWindowEnabled(h) || IsHungAppWindow(h)) return false;
        long ex = GetWindowLongPtrW(h, ExStyle);
        long style = GetWindowLongPtrW(h, -16);
        if ((ex & (Topmost | Tool | 0x08000000)) != 0 || (style & 0x40000000) != 0 ||
            ((ex & AppWindow) == 0 && GetWindow(h, 4) != 0)) return false;
        var cls = new StringBuilder(180);
        GetClassNameW(h, cls, cls.Capacity);
        if (cls.ToString() is "Progman" or "WorkerW" or "Shell_TrayWnd" or "Shell_SecondaryTrayWnd"
            or "Windows.UI.Core.CoreWindow" or "#32770" or "#32768" or "TaskListThumbnailWnd") return false;
        Box box = Frame(h);
        // Do not require a native title bar: Chromium and chat clients draw their own.
        return box.W >= 160 && box.H >= 80 && ((style & 0x40000) != 0 || (ex & AppWindow) != 0 ||
            ((style & 0xc00000) != 0 && Title(h).Length > 0));
    }

    public static bool Elevated(WindowId id)
    {
        var process = OpenProcess(0x1000, false, id.Process);
        if (process == 0) return false; // unknown, check the result of the individual operation
        try
        {
            if (!OpenProcessToken(process, 8, out var token)) return false;
            try { return GetTokenInformation(token, 20, out int elevated, 4, out _) && elevated != 0; }
            finally { CloseHandle(token); }
        }
        finally { CloseHandle(process); }
    }

    public static List<WindowId> Windows()
    {
        var list = new List<WindowId>();
        EnumWindows((h, _) => { var id = Id(h); if (Eligible(id)) list.Add(id); return true; }, 0);
        return list;
    }

    public static WindowId Target(Pixel cursor, IReadOnlyCollection<WindowId> skip)
    {
        WindowId result = default;
        // EnumWindows starts at the front. Do not select a window hidden behind a dialog.
        EnumWindows((h, _) =>
        {
            if (!IsWindowVisible(h) || IsIconic(h)) return true;
            var id = Id(h);
            if (!id.Valid || id.Process == Environment.ProcessId || skip.Contains(id) ||
                !Frame(h).Contains(cursor) || Cloaked(h)) return true;
            long ex = GetWindowLongPtrW(h, ExStyle);
            if ((ex & 0x20) != 0 || (ex & 0x08000000) != 0) return true;
            if (Eligible(id)) result = id;
            return false;
        }, 0);
        return result;
    }

    public static ImageSource? Icon(WindowId id)
    {
        if (!Alive(id)) return null;
        var icon = GetClassLongPtrW(id.Handle, -34);
        if (icon == 0) icon = GetClassLongPtrW(id.Handle, -14);
        if (icon == 0) SendMessageTimeoutW(id.Handle, 0x7f, 2, 0, 2, 40, out icon);
        if (icon == 0) return null;
        try
        {
            var result = Imaging.CreateBitmapSourceFromHIcon(icon, Int32Rect.Empty, BitmapSizeOptions.FromEmptyOptions());
            result.Freeze();
            return result;
        }
        catch (Exception ex) when (ex is ArgumentException or ExternalException or InvalidOperationException or NotSupportedException) { return null; }
    }

    public static bool Place(WindowId id, Box dest)
    {
        if (!dest.Valid || !Visible(id) || IsZoomed(id.Handle)) return false;
        var h = id.Handle;
        var visible = Frame(h);
        if (!visible.Valid || !GetWindowRect(h, out var raw)) return false;
        if (visible.Near(dest, 0)) return true;
        var outer = dest.WithBorders(visible, raw.Box);
        return SetWindowPos(h, 0, outer.X, outer.Y, outer.W, outer.H, Async | NoActivate | NoOwner | NoZOrder);
    }

    public static void Layer(nint hwnd, nint below)
    {
        if (hwnd == 0 || below == 0 || hwnd == below || GetWindow(hwnd, 3) == below) return;
        if ((GetWindowLongPtrW(below, ExStyle) & Topmost) != 0) return;
        SetWindowPos(hwnd, below, 0, 0, 0, 0, NoSize | NoMove | NoOwner | NoActivate | Async);
    }

    public static void Configure(nint hwnd, bool passThrough)
    {
        long style = GetWindowLongPtrW(hwnd, ExStyle);
        style = (style | Tool) & ~AppWindow;
        if (passThrough) style |= 0x08000020; // transparent preview, never receives focus
        SetWindowLongPtrW(hwnd, ExStyle, (nint)style);
    }

    public static void Overlay(nint hwnd, Box frame) =>
        SetWindowPos(hwnd, 0, frame.X, frame.Y, frame.W, frame.H, NoActivate | NoOwner | NoZOrder);

    public static bool Activate(WindowId id)
    {
        if (!Alive(id)) return false;
        if (IsIconic(id.Handle)) Restore(id);
        return SetForegroundWindow(id.Handle) || GetForegroundWindow() == id.Handle;
    }
    public static void Restore(WindowId id) { if (Alive(id)) ShowWindowAsync(id.Handle, 9); }
    internal static void Maximize(WindowId id) { if (Alive(id)) ShowWindowAsync(id.Handle, 3); }
    public static void ShowInactive(WindowId id) { if (Alive(id)) ShowWindowAsync(id.Handle, 4); }
    public static void Minimize(WindowId id) { if (Alive(id)) ShowWindowAsync(id.Handle, 7); }
    public static bool RequestClose(WindowId id) => Alive(id) && PostMessageW(id.Handle, 0x10, 0, 0);
}
