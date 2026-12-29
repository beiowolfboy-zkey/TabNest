using System.Globalization;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Threading;
using static TabNest.UI;

namespace TabNest;

internal sealed class Strip : FrameworkElement
{
    readonly Session group;
    Group Model => group.Model;
    readonly Typeface normal = new(UI.Font, FontStyles.Normal, FontWeights.Medium, FontStretches.Normal);
    readonly Typeface bold = new(UI.Font, FontStyles.Normal, FontWeights.SemiBold, FontStretches.Normal);
    readonly List<(WindowId Id, Rect Tile)> tiles = [];
    readonly Rect[] tools = new Rect[3];
    bool reveal = true, moving, dragged;
    Preferences Options => group.Desktop.Options;
    bool dark;
    public void RefreshStyle()
    {
        var theme = group.Desktop.Options.Theme;
        dark = theme == Theme.Dark || (theme == Theme.System && UI.Dark());
        Refresh(false);
    }
    double previousWidth;
    int offset, capacity;
    Point hover = new(-1, -1);
    Pixel down;
    Box old;
    int dpi;
    WindowId pressed;
    WindowId dropTarget;
    readonly DispatcherTimer dropTimer;
    public Strip(Session session)
    {
        group = session;
        RefreshStyle();
        ToolTipService.SetInitialShowDelay(this, 550);
        TextOptions.SetTextFormattingMode(this, TextFormattingMode.Display);
        Focusable = false;
        AllowDrop = true;
        DragEnter += OnContentDrag;
        DragOver += OnContentDrag;
        DragLeave += (_, _) => CancelContentDrag();
        Drop += (_, e) => { CancelContentDrag(); e.Handled = true; };
        dropTimer = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(350) };
        dropTimer.Tick += (_, _) =>
        {
            dropTimer.Stop();
            if (dropTarget.Valid && Model.Tabs.Contains(dropTarget)) group.Choose(dropTarget);
        };
    }
    void CancelContentDrag() { dropTimer.Stop(); dropTarget = default; }
    void OnContentDrag(object sender, DragEventArgs e)
    {
        e.Effects = e.Data.GetFormats().Length > 0 ? DragDropEffects.Copy : DragDropEffects.None;
        e.Handled = true;
        if (e.Effects == DragDropEffects.None) { CancelContentDrag(); return; }
        var id = Hit(e.GetPosition(this)).Id;
        if (!id.Valid || id == Model.Active) { CancelContentDrag(); return; }
        if (id != dropTarget)
        {
            dropTimer.Stop();
            dropTarget = id;
            dropTimer.Start();
        }
    }
    public void Refresh(bool showSelected)
    {
        reveal |= showSelected;
        InvalidateVisual();
    }

    FormattedText Text(string value, bool selected = false) => new(value,
        CultureInfo.CurrentUICulture, FlowDirection.LeftToRight, selected || Options.Bold ? bold : normal, 12.2,
        selected ? Brushes.White : Paint(dark ? 0xffedf1f7 : 0xff242d39), VisualTreeHelper.GetDpi(this).PixelsPerDip);

    void ArrangeTabs(double width)
    {
        if (Math.Abs(previousWidth - width) > 0.5) reveal = true;
        previousWidth = width;
        tiles.Clear();
        double button = Math.Clamp((width - 70) / 3, 14, 27);
        double room = Math.Max(1, width - 15 - 3 * button);
        capacity = Math.Min(Model.Tabs.Count, Math.Max(1, (int)((room + 2) / 84)));
        int selected = Model.Tabs.ToList().IndexOf(Model.Active);
        if (reveal)
        {
            if (selected < offset) offset = selected;
            if (selected >= offset + capacity) offset = selected - capacity + 1;
            reveal = false;
        }
        offset = Math.Clamp(offset, 0, Model.Tabs.Count - capacity);
        var shown = Model.Tabs.Skip(offset).Take(capacity).ToArray();
        var desired = shown.Select(id => Math.Ceiling(Text(group.Name(id), true).Width) + 52).ToArray();
        var widths = Layout.TabWidths(room - 2 * (capacity - 1), desired, Options.MaxWidth);
        double x = 5;
        for (int i = 0; i < shown.Length; i++)
        {
            tiles.Add((shown[i], new Rect(x, 2, widths[i], Options.TabHeight - 4)));
            x += widths[i] + 2;
        }
        x = Options.ButtonsRight ? width - 5 - 3 * button : x + 2;
        for (int i = 0; i < tools.Length; i++) { tools[i] = new(x, 2, button, Options.TabHeight - 4); x += button; }
    }

    protected override void OnRender(DrawingContext dc)
    {
        if (group.Disposed || ActualWidth < 1 || ActualHeight < 1) return;
        var w = ActualWidth;
        ArrangeTabs(w);
        // Keep layered-window hit testing alive at full transparency.
        double opacity = Math.Max(1.0 / 255, 1 - Options.Transparency / 100.0);
        double dy = (Options.TabHeight - 30) / 2.0;
        dc.PushOpacity(opacity);
        dc.DrawRoundedRectangle(Paint(dark ? 0xff2c333c : 0xffe1e7ef),
            new Pen(Paint(dark ? 0x60495567u : 0x456f8094), 1), new Rect(.5, .5, Math.Max(0, w - 1), ActualHeight + 12), 11, 11);
        dc.Pop();
        foreach (var (id, r) in tiles)
        {
            bool active = Model.Active == id, over = r.Contains(hover);
            uint tint = active ? group.Color switch
            {
                Tint.Blue => 0xff1856a1,
                Tint.Green => 0xff126753,
                Tint.Purple => 0xff6741a5,
                Tint.Rose => 0xffa33158,
                _ => dark ? 0xff0e131a : 0xff303b4c
            } :
                (dark ? (over ? 0xff535e6e : 0xff404853) : (over ? 0xffffffff : 0xfff4f7fa));
            dc.PushOpacity(opacity);
            dc.DrawRoundedRectangle(Paint(tint), null, r, 7, 7);
            dc.Pop();
            if (active && Options.Transparency > 0)
                dc.DrawRoundedRectangle(Accent, null, new Rect(r.Left + r.Width / 3, r.Bottom - 2, r.Width / 3, 2), 1, 1);
            var ink = Paint(active ? 0xfff3f7ff : (dark ? 0xffdee5ee : 0xff4a586b));
            if (r.Width > 20 && Model.Paired && !active && (id == Model.Main || id == Model.Other))
                dc.DrawRoundedRectangle(Accent, null, new Rect(r.Left + 10, r.Bottom - 2, r.Width - 20, 2), 1, 1);
            if (r.Width < 45) continue;
            dc.DrawImage(group.Icon(id) ?? Logo, new Rect(r.X + 7, dy + 7.5, 15, 15));
            bool eject = r.Width >= 74;
            var title = Text(group.Name(id), active);
            title.MaxLineCount = 1;
            bool badge = group.HasBadge(id);
            title.MaxTextWidth = Math.Max(1, r.Width - (eject ? 49 : 30) - (badge ? 14 : 0));
            title.Trimming = TextTrimming.CharacterEllipsis;
            dc.DrawText(title, new Point(r.X + 27, Math.Round(dy + 15 - title.Height / 2)));
            if (badge)
            {
                double x = r.Right - (eject ? 32 : 12);
                dc.DrawEllipse(Paint(0xffe5484d), null, new Point(x, r.Top + r.Height / 2), 4, 4);
            }
            if (eject)
            {
                var hit = Eject(r);
                if (hit.Contains(hover))
                    dc.DrawRoundedRectangle(Paint(active || dark ? 0x30ffffffu : 0x18000000), null, hit, 4, 4);
                dc.PushTransform(new TranslateTransform(0, dy));
                var p = Stroke(ink, 1.2);
                double x = r.Right - 15;
                dc.DrawRoundedRectangle(null, p, new Rect(x - 5, 10, 10, 10), 1.6, 1.6);
                dc.DrawLine(p, new(x - 2, 17), new(x + 2, 13));
                dc.DrawLine(p, new(x - 1, 13), new(x + 2, 13));
                dc.DrawLine(p, new(x + 2, 13), new(x + 2, 16));
                dc.Pop();
            }
        }
        for (int i = 0; i < 3; i++)
        {
            var box = tools[i];
            if (box.Contains(hover))
                dc.DrawRoundedRectangle(Paint(dark ? 0x24ffffffu : 0x11000000), null, box, 6, 6);
            var pen = Stroke(i == 0 && Model.Paired ? Accent : Paint(dark ? 0xffe0e7f1 : 0xff354254), 1.5);
            double x = Math.Round(box.Left + box.Width / 2);
            dc.PushTransform(new TranslateTransform(0, dy));
            if (i == 0)
            {
                dc.DrawRoundedRectangle(null, pen, new Rect(x - 7, 9.5, 14, 11), 2, 2);
                dc.DrawLine(pen, new(x, 10), new(x, 20));
            }
            else if (i == 1)
            {
                dc.DrawRoundedRectangle(null, pen, new Rect(x - 6, 12, 12, 9), 1.5, 1.5);
                dc.DrawLine(pen, new(x - 5, 9), new(x + 5, 9));
                dc.DrawLine(pen, new(x - 3, 6.5), new(x + 3, 6.5));
            }
            else
            {
                dc.DrawLine(pen, new(x - 5.5, 15), new(x + 5.5, 15));
                dc.DrawLine(pen, new(x, 9.5), new(x, 20.5));
            }
            dc.Pop();
        }
    }

    static Pen Stroke(Brush brush, double width) => new(brush, width)
    { StartLineCap = PenLineCap.Round, EndLineCap = PenLineCap.Round };
    static Rect Eject(Rect r) => new(r.Right - 23, r.Top + (r.Height - 18) / 2, 17, 18);
    (WindowId Id, Rect Tile) Hit(Point p) => tiles.FirstOrDefault(t => t.Tile.Contains(p));
    int Tool(Point p) => Array.FindIndex(tools, r => r.Contains(p));

    protected override void OnMouseMove(MouseEventArgs e)
    {
        if (group.Disposed) return;
        var p = e.GetPosition(this);
        if (IsMouseCaptured)
        {
            var cursor = Native.CursorPos;
            if (!dragged && !cursor.MovedFrom(down, 5)) return;
            dragged = true;
            Cursor = moving ? Cursors.SizeAll : Cursors.Hand;
            if (moving)
            {
                var s = Native.Screen(new Box(cursor.X, cursor.Y, 1, 1));
                group.Translate(s.Drag(old, down, cursor, dpi), true);
            }
            return;
        }
        var h = Hit(p);
        int tool = Tool(p);
        if (Hit(hover) != h || Tool(hover) != tool || h.Id.Valid && Eject(h.Tile).Contains(p) != Eject(h.Tile).Contains(hover))
        {
            ToolTip = tool switch
            {
                0 => T("分屏浏览", "Split view"),
                1 => T("所有标签页和分组操作", "All tabs and group actions"),
                2 => T("添加窗口", "Add a window"),
                _ => h.Id.Valid ? (Eject(h.Tile).Contains(p) ? T("移出分组", "Detach") : group.Name(h.Id)) : null
            };
            InvalidateVisual();
        }
        hover = p;
        Cursor = h.Id.Valid || tool >= 0 ? Cursors.Hand : Cursors.SizeAll;
    }
    protected override void OnMouseLeave(MouseEventArgs e)
    {
        hover = new(-1, -1);
        InvalidateVisual();
    }
    protected override void OnMouseWheel(MouseWheelEventArgs e)
    {
        offset = Math.Clamp(offset - Math.Sign(e.Delta), 0, Math.Max(0, Model.Tabs.Count - capacity));
        Refresh(false);
        e.Handled = true;
    }
    protected override void OnMouseDown(MouseButtonEventArgs e)
    {
        if (group.Disposed) return;
        var p = e.GetPosition(this);
        var h = Hit(p);
        e.Handled = true;
        if (e.ChangedButton == MouseButton.Middle)
        {
            if (h.Id.Valid && !Native.RequestClose(h.Id))
                group.Desktop.Tip(T("应用未接受关闭请求。", "The app declined the close request."));
            return;
        }
        if (e.ChangedButton == MouseButton.Right) { Actions(h.Id); return; }
        if (e.ChangedButton != MouseButton.Left) return;
        switch (Tool(p))
        {
            case 0: SplitMenu(); return;
            case 1: Actions(default); return;
            case 2: group.Desktop.Pick(group); return;
        }
        if (h.Id.Valid && h.Tile.Width >= 74 && Eject(h.Tile).Contains(p))
        {
            group.Remove(h.Id, user: true);
            return;
        }
        if (e.ClickCount == 2) { group.Zoom(); return; }
        pressed = h.Id;
        down = Native.CursorPos;
        old = Model.Outer;
        dpi = Native.Screen(old).Dpi;
        moving = !pressed.Valid || Native.Down(0x12);
        dragged = false;
        CaptureMouse();
    }

    protected override void OnMouseUp(MouseButtonEventArgs e)
    {
        if (!IsMouseCaptured || e.ChangedButton != MouseButton.Left) return;
        e.Handled = true;
        var cursor = Native.CursorPos;
        var p = e.GetPosition(this);
        var id = pressed;
        pressed = default;
        bool moved = dragged;
        dragged = false;
        ReleaseMouseCapture();
        if (group.Disposed) return;
        if (moving)
        {
            if (moved)
            {
                var s = Native.Screen(new Box(cursor.X, cursor.Y, 1, 1));
                group.Translate(s.Drag(old, down, cursor, dpi), false);
            }
            else group.Choose(Model.Active);
        }
        else if (!moved) group.Choose(id);
        else if (group.Desktop.Transfer(group, id, cursor)) return;
        else if (p.X >= 0 && p.X < ActualWidth && p.Y >= -10 && p.Y <= Options.TabHeight + 10)
        {
            var target = Hit(p).Id;
            Model.Reorder(id, target.Valid ? Model.Tabs.ToList().IndexOf(target) : Model.Tabs.Count);
            Refresh(true);
        }
        else group.Remove(id, cursor, user: true);
    }
    protected override void OnLostMouseCapture(MouseEventArgs e)
    {
        if (moving && dragged) group.Settle();
        dragged = false;
        pressed = default;
    }

    ContextMenu Popup() => new()
    {
        PlacementTarget = this,
        Placement = System.Windows.Controls.Primitives.PlacementMode.MousePoint,
        FontFamily = UI.Font,
        MinWidth = 185
    };
    static MenuItem Item(string name, Action? action = null)
    {
        var m = new MenuItem { Header = new TextBlock { Text = name, MaxWidth = 360, TextTrimming = TextTrimming.CharacterEllipsis } };
        if (action != null) m.Click += (_, _) => action();
        return m;
    }
    void SplitMenu()
    {
        var menu = Popup();
        if (Model.Paired)
        {
            menu.Items.Add(Item(T("退出分屏", "Exit split view"), group.Unpair));
            menu.Items.Add(new Separator());
        }
        foreach (var axis in new[] { Axis.Across, Axis.Down })
        {
            var m = Item(axis == Axis.Across ? T("左右分屏", "Side by side") : T("上下分屏", "Top and bottom"));
            foreach (var t in Model.Tabs.Where(t => t != Model.Active))
                m.Items.Add(Item(group.Name(t), () => group.Pair(t, axis)));
            menu.Items.Add(m);
        }
        menu.IsOpen = true;
    }

    void Actions(WindowId target)
    {
        var menu = Popup();
        foreach (var t in Model.Tabs)
        {
            var item = Item(group.Name(t), () => group.Choose(t));
            item.IsChecked = t == Model.Active;
            menu.Items.Add(item);
        }
        menu.Items.Add(new Separator());
        menu.Items.Add(Item(T("添加窗口…", "Add a window…"), () => group.Desktop.Pick(group)));
        menu.Items.Add(Item(T("整组放大 / 还原", "Expand / restore group"), group.Zoom));
        if (Model.Paired) menu.Items.Add(Item(T("退出分屏", "Exit split view"), group.Unpair));
        menu.Items.Add(Item(T("移出标签", "Detach tab"), () => group.Remove(target.Valid ? target : Model.Active, user: true)));
        var colors = Item(T("分组配色", "Group color"));
        foreach (var color in Enum.GetValues<Tint>())
        {
            var option = Item(UI.ColorName(color), () => { group.Color = color; Refresh(false); });
            option.IsChecked = group.Color == color;
            colors.Items.Add(option);
        }
        menu.Items.Add(colors);
        menu.Items.Add(Item(T("保存分组", "Save group"), () => group.Desktop.Save(group)));
        menu.Items.Add(Item(T("设置…", "Settings…"), () => group.Desktop.ShowSettings()));
        menu.Items.Add(Item(T("解散分组", "Ungroup"), group.Dissolve));
        menu.IsOpen = true;
    }
}
