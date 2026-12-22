using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Shapes;

namespace TabNest;

internal static class UI
{
    static readonly bool Chinese = System.Globalization.CultureInfo.CurrentUICulture.TwoLetterISOLanguageName == "zh";
    public static string T(string zh, string en) => Chinese ? zh : en;
    public static SolidColorBrush Paint(uint argb)
    {
        var brush = new SolidColorBrush(Color.FromArgb((byte)(argb >> 24), (byte)(argb >> 16), (byte)(argb >> 8), (byte)argb));
        brush.Freeze();
        return brush;
    }
    public static readonly FontFamily Font = new("Segoe UI Variable Text, Segoe UI, Microsoft YaHei UI");
    public static readonly Brush Accent = Paint(0xff2785f8);
    public static readonly ImageSource Logo = BitmapFrameFromIcon();
    static ImageSource BitmapFrameFromIcon()
    {
        using var stream = Application.GetResourceStream(new Uri("TabNest.ico", UriKind.Relative)).Stream;
        var decoder = new System.Windows.Media.Imaging.IconBitmapDecoder(stream,
            System.Windows.Media.Imaging.BitmapCreateOptions.PreservePixelFormat,
            System.Windows.Media.Imaging.BitmapCacheOption.OnLoad);
        var image = decoder.Frames.OrderByDescending(f => f.PixelWidth).First();
        image.Freeze();
        return image;
    }

    public static string ColorName(Tint color) => color switch
    {
        Tint.Blue => T("蓝色", "Blue"),
        Tint.Green => T("绿色", "Green"),
        Tint.Purple => T("紫色", "Purple"),
        Tint.Rose => T("玫红", "Rose"),
        _ => T("灰色", "Slate")
    };

    public static bool Dark()
    {
        try
        {
            return Microsoft.Win32.Registry.GetValue(
                @"HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize",
                "AppsUseLightTheme", 1) is 0;
        }
        catch (System.Security.SecurityException) { return false; }
    }
    public static string Name(WindowId id)
    {
        var name = Native.Title(id.Handle);
        if (name.Length > 0) return name;
        try
        {
            using var p = System.Diagnostics.Process.GetProcessById((int)id.Process);
            return p.ProcessName;
        }
        catch (Exception e) when (e is ArgumentException or System.ComponentModel.Win32Exception or InvalidOperationException)
        { return T("窗口", "Window"); }
    }
}

// Windows are never reparented. The strip sits directly behind the foreground
// member, with a short backing under its rounded corners.
internal sealed class Surface : Window
{
    public nint Handle { get; }
    public Box BoundsPx { get; private set; }

    public Surface(UIElement content, bool preview = false)
    {
        WindowStyle = WindowStyle.None;
        AllowsTransparency = true;
        Background = Brushes.Transparent;
        ResizeMode = ResizeMode.NoResize;
        ShowInTaskbar = false;
        ShowActivated = false;
        Topmost = preview;
        SizeToContent = SizeToContent.Manual;
        Width = Height = 1;
        UseLayoutRounding = true;
        SnapsToDevicePixels = true;
        Content = content;
        Handle = new WindowInteropHelper(this).EnsureHandle();
        Native.Configure(Handle, preview);
    }

    public void At(Box frame)
    {
        if (!frame.Valid) { HideLayer(); return; }
        if (IsVisible && BoundsPx == frame && Native.ActualBounds(Handle).Near(frame, 0)) return;
        BoundsPx = frame;
        if (!IsVisible)
        {
            Native.Overlay(Handle, frame);
            Show();
        }
        Native.Overlay(Handle, frame);
    }
    public void HideLayer()
    {
        if (IsVisible) Hide();
        BoundsPx = default;
    }

    public static Surface Preview()
    {
        var label = new Border
        {
            Background = UI.Paint(0xf31869dc),
            CornerRadius = new(18),
            Padding = new(20, 10, 20, 10),
            HorizontalAlignment = HorizontalAlignment.Center,
            VerticalAlignment = VerticalAlignment.Center,
            Child = new TextBlock
            {
                Foreground = Brushes.White,
                FontFamily = UI.Font,
                FontSize = 14,
                FontWeight = FontWeights.SemiBold,
                Text = UI.T("松开鼠标合并窗口", "Release to group windows")
            }
        };
        return new Surface(new Border
        {
            BorderBrush = UI.Accent,
            Background = UI.Paint(0x25258cff),
            BorderThickness = new(3),
            CornerRadius = new(10),
            IsHitTestVisible = false,
            Child = label
        }, true);
    }
}

internal sealed class Divider : Border
{
    readonly Session group;
    readonly Border grip = new() { CornerRadius = new(2), Background = UI.Paint(0xffecf5ff) };
    public Divider(Session owner)
    {
        group = owner;
        Child = grip;
        Background = UI.Paint(0xff4489df);
        MouseEnter += (_, _) => Background = UI.Accent;
        MouseLeave += (_, _) => Background = UI.Paint(0xff4489df);
        MouseLeftButtonDown += (_, e) => { CaptureMouse(); e.Handled = true; };
        MouseMove += (_, e) =>
        {
            if (IsMouseCaptured && e.LeftButton == MouseButtonState.Pressed) group.Divide(Native.CursorPos);
        };
        MouseLeftButtonUp += (_, _) => ReleaseMouseCapture();
        LostMouseCapture += (_, _) => group.Settle();
    }
    public void Direction(Axis axis)
    {
        bool down = axis == Axis.Down;
        Cursor = down ? Cursors.SizeNS : Cursors.SizeWE;
        grip.Width = down ? 24 : 2;
        grip.Height = down ? 2 : 24;
    }
}
