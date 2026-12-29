using static TabNest.UI;

namespace TabNest;

internal sealed class Session : IDisposable
{
    readonly Desktop desk;
    readonly Strip strip;
    readonly Divider grip;
    readonly Surface bar, divider;
    readonly Dictionary<WindowId, (string Name, System.Windows.Media.ImageSource? Icon)> labels = [];
    readonly HashSet<WindowId> badges = [];
    readonly HashSet<WindowId> placedMinimized = [];
    public Group Model { get; }
    public Layout Parts { get; private set; }
    public bool Dragging => strip.IsMouseCaptured || grip.IsMouseCaptured;
    public bool Disposed { get; private set; }
    public bool HasStrip(Pixel point) => bar.IsVisible && Parts.Strip.Contains(point);
    internal bool StripVisible => bar.IsVisible;
    internal Box StripFrame => Native.ActualBounds(bar.Handle);
    public bool IsPanel(nint h) => bar.Handle == h || divider.Handle == h;
    public string Name(WindowId id) => labels.TryGetValue(id, out var l) ? l.Name : "";
    public bool HasBadge(WindowId id) => badges.Contains(id);
    public System.Windows.Media.ImageSource? Icon(WindowId id) => labels.TryGetValue(id, out var l) ? l.Icon : null;
    public string Label => string.Join("  ·  ", Model.Tabs.Select(Name).Select(s => s.Length > 24 ? s[..23] + "…" : s));
    public Desktop Desktop => desk;
    public string? AutoApp { get; set; }
    public Tint Color { get; set; }
    public void RefreshStyle() => strip.RefreshStyle();

    bool maximized, minimized, following, pendingCheck, settleRetry;
    bool obscured;
    long settleAt, lastLabels, minimizeAt;
    Box lastSeen;
    nint lastFront;

    public Session(Desktop desktop, Group model)
    {
        desk = desktop;
        Model = model;
        Color = desktop.Options.Color;
        strip = new Strip(this);
        grip = new Divider(this);
        bar = new Surface(strip);
        divider = new Surface(grip);
        RefreshNames();
    }

    void RefreshNames()
    {
        bool changed = false;
        foreach (var id in Model.Tabs)
        {
            var title = UI.Name(id);
            if (!labels.TryGetValue(id, out var c)) { labels[id] = (title, Native.Icon(id)); changed = true; }
            else if (c.Name != title)
            {
                if (id != Model.Active) badges.Add(id);
                labels[id] = (title, c.Icon); changed = true;
            }
        }
        if (changed) strip.Refresh(false);
    }

    public void Adopt(IEnumerable<WindowId> ids, WindowId select, bool activate = true)
    {
        foreach (var id in ids) Model.Add(id);
        RefreshNames();
        Present(select, activate);
    }

    public void Present(WindowId select, bool activate = true)
    {
        foreach (var id in Model.Tabs)
            if (Native.IsZoomed(id.Handle) || Native.IsIconic(id.Handle)) Native.Restore(id);
        Model.Select(select);
        minimized = maximized = false;
        LayoutWindows();
        if (activate) Focus(select);
    }

    public void Choose(WindowId id)
    {
        if (Disposed || !Model.Tabs.Contains(id) || !Native.Alive(id)) return;
        if (Native.IsIconic(id.Handle)) Native.Restore(id);
        if (!Focus(id)) return;
        badges.Remove(id);
        strip.Refresh(false);
        if (!minimized && !maximized)
        {
            Model.Select(id);
            LayoutWindows();
        }
    }
    bool Focus(WindowId id)
    {
        if (Native.Activate(id)) return true;
        desk.Tip(T("请从任务栏切到该窗口，或先处理应用弹窗。", "Select this window in the taskbar or dismiss its dialog first."));
        return false;
    }

    public void Pair(WindowId id, Axis axis)
    {
        if (Disposed || !Native.Visible(id)) return;
        Model.Pair(id, axis);
        LayoutWindows();
        Focus(Model.Active);
    }
    public void Unpair() { if (Disposed) return; Model.Unpair(); LayoutWindows(); Focus(Model.Active); }
    public void Divide(Pixel mouse)
    {
        if (Model.Split is not Axis axis || Disposed) return;
        Model.SetRatio(Parts.RatioAt(mouse, axis));
        LayoutWindows(live: true);
    }
    public void Zoom()
    {
        if (Disposed) return;
        Model.Zoom(desk.Screen(Model.Outer).Work);
        LayoutWindows();
        Focus(Model.Active);
    }
    public void Translate(Box frame, bool live)
    {
        if (Disposed) return;
        Model.Move(live ? frame : frame.Fit(desk.Screen(frame).Work));
        LayoutWindows(live: live);
        if (!live) Focus(Model.Active);
    }
    public void Settle()
    {
        if (!Disposed && !maximized && !minimized) LayoutWindows();
    }

    public void Remove(WindowId id, Pixel? drop = null, bool user = false)
    {
        if (Disposed || !Model.Tabs.Contains(id)) return;
        var old = Model.Outer;
        Model.Remove(id);
        labels.Remove(id);
        placedMinimized.Remove(id);
        if (Model.Tabs.Count < 2)
        {
            var sole = Model.Active;
            desk.Forget(this);
            if (Native.Visible(sole) && !Native.IsZoomed(sole.Handle))
                Native.Place(sole, old.Fit(desk.Screen(old).Work));
        }
        else if (!maximized && !minimized) LayoutWindows();
        if (user && Native.Alive(id))
        {
            var target = drop is Pixel p ? new Box(p.X - old.W / 2, p.Y - 15, old.W, old.H) : old.Shift(44, 52);
            var area = drop is Pixel cursor ? new Box(cursor.X, cursor.Y, 1, 1) : target;
            var work = desk.Screen(area).Work;
            var result = target.Fit(work);
            if (result.Near(old, 4))
                result = new Box(old.X + 36, old.Y + 36, Math.Max(240, old.W - 80), Math.Max(160, old.H - 80)).Fit(work);
            Native.Place(id, result);
            Native.Activate(id);
        }
    }

    public void Dissolve()
    {
        // Never close client windows, even if a tab or the entire group disappears.
        if (Model.Paired && !minimized && !maximized) { Model.Unpair(); LayoutWindows(); }
        desk.Forget(this);
    }

    Box Slot(WindowId id) => id == Model.Other ? Parts.Other : Parts.Main;

    void LayoutWindows(WindowId except = default, bool live = false, bool retry = false)
    {
        if (Disposed) return;
        var screen = desk.Screen(Model.Outer);
        Parts = Layout.Make(Model.Outer, screen.Bar, screen.Gap, Model.Split, Model.Ratio);
        bool refused = false;
        foreach (var id in Model.Tabs)
        {
            if (id == except || !Native.Visible(id) || Native.IsZoomed(id.Handle)) continue;
            if (!Native.Place(id, Slot(id))) refused = true;
        }
        if (refused && !live) desk.Tip(T("部分窗口拒绝移动，请检查权限。", "Some windows could not be moved. Check their permissions."));
        if (!minimized && !maximized && !obscured)
        {
            var s = Parts.Strip;
            bar.At(s with { H = s.H + screen.Px(9) });
            if (Model.Split is Axis axis)
            {
                grip.Direction(axis);
                divider.At(Parts.Divider);
            }
            else divider.HideLayer();
            if (!live) { strip.Refresh(true); Stack(); }
        }
        if (!live)
        {
            settleAt = Environment.TickCount64 + 210;
            settleRetry = retry;
            pendingCheck = true;
            lastSeen = Slot(Model.Active);
        }
    }

    void Stack()
    {
        var top = Model.Active;
        if (!Native.Visible(top)) return;
        nint anchor = top.Handle;
        if (Model.Paired)
        {
            var peer = top == Model.Main ? Model.Other : Model.Main;
            if (Native.Visible(peer)) { Native.Layer(peer.Handle, anchor); anchor = peer.Handle; }
            Native.Layer(divider.Handle, anchor);
            anchor = divider.Handle;
        }
        Native.Layer(bar.Handle, anchor);
        anchor = bar.Handle;
        foreach (var id in Model.Tabs)
        {
            if (id == top || id == Model.Other || id == Model.Main || !Native.Visible(id)) continue;
            Native.Layer(id.Handle, anchor);
            anchor = id.Handle;
        }
    }

    void Hide()
    {
        bar.HideLayer();
        divider.HideLayer();
    }

    public void Poll(nint front, bool mouse, long now)
    {
        if (Disposed) return;
        if (now - lastLabels > 650)
        {
            lastLabels = now;
            foreach (var t in Model.Tabs.ToArray())
            {
                if (!Native.Alive(t) || (!Native.IsWindowVisible(t.Handle) && !Native.IsIconic(t.Handle)))
                    Remove(t);
                if (Disposed) return;
            }
            RefreshNames();
        }
        if (Dragging || IsPanel(front)) return;
        var active = Model.Active;
        if (!Native.Alive(active)) { Remove(active); return; }
        var focus = Model.Tabs.FirstOrDefault(x => x.Handle == front);
        if (!minimized && Native.IsIconic(active.Handle))
        {
            minimized = true;
            minimizeAt = now;
            Hide();
            foreach (var t in Model.Tabs)
                if (t != active && Native.Visible(t)) { placedMinimized.Add(t); Native.Minimize(t); }
            lastFront = 0;
            return;
        }
        if (minimized)
        {
            if (!focus.Valid || !Native.Visible(focus) ||
                (placedMinimized.Contains(focus) && now - minimizeAt < 250)) return;
            minimized = false;
            foreach (var t in Model.Tabs)
                if (t != focus && Native.IsIconic(t.Handle)) Native.ShowInactive(t);
            placedMinimized.Clear();
            Model.Select(focus);
            if (!Native.IsZoomed(front)) LayoutWindows();
        }

        if (focus.Valid && focus != Model.Active && Native.Visible(focus))
        {
            bool replacedPane = Model.Paired && focus != Model.Main && focus != Model.Other;
            Model.Select(focus);
            strip.Refresh(true);
            if (!Native.IsZoomed(front) && !maximized)
            {
                if (replacedPane) LayoutWindows();
                else { Stack(); lastSeen = Slot(focus); }
            }
        }
        active = Model.Active;
        if (!Native.Visible(active))
        {
            obscured = true;
            Hide();
            return;
        }

        var box = Native.Frame(active.Handle);
        if (!box.Valid) return;
        var screen = desk.Screen(box);
        if (Native.IsZoomed(active.Handle) || screen.FillsMonitor(box))
        {
            if (!maximized) { Hide(); maximized = true; }
            lastFront = 0;
            return;
        }
        if (maximized || obscured)
        {
            maximized = obscured = false;
            if (!Model.Paired) Model.Move(screen.ForWindow(box, Native.IsWindowArranged(active.Handle)));
            LayoutWindows();
        }
        if (front != lastFront)
        {
            lastFront = front;
            if (focus.Valid) Stack();
        }
        if (mouse && !desk.DraggingSurface && desk.PressedWindow == active)
        {
            var source = Slot(active);
            if (!box.Near(source) && !Native.IsWindowArranged(active.Handle))
            {
                if (Model.Paired)
                    Model.Move(Parts.FollowPane(Model.Outer, source, box, Model.Split!.Value));
                else
                    Model.Move(new Box(box.X, box.Y - screen.Bar, box.W, box.H + screen.Bar));
                following = true;
                LayoutWindows(active, live: true);
            }
            return;
        }
        if (following && !mouse)
        {
            following = false;
            if (screen.NewSnap(box, Slot(active), Native.IsWindowArranged(active.Handle))) Model.Move(box.Fit(screen.Work));
            else if (!Model.Paired) Model.Move(screen.FromContent(box));
            else Model.Move(Model.Outer.Fit(screen.Work));
            LayoutWindows();
            return;
        }
        if (mouse || now < settleAt) return;
        if (pendingCheck)
        {
            pendingCheck = false;
            // A DPI transition can resize the native overlay after WPF
            // receives WM_DPICHANGED. Reconcile once the client has settled.
            var header = Parts.Strip;
            var scale = desk.Screen(Model.Outer);
            bar.At(header with { H = header.H + scale.Px(9) });
            if (Model.Paired) divider.At(Parts.Divider);
            if (focus.Valid && screen.NewSnap(box, Slot(active), Native.IsWindowArranged(active.Handle)) &&
                !box.Near(Model.Outer, 2))
            {
                Model.Move(box.Fit(screen.Work));
                LayoutWindows();
                return;
            }
            if (!settleRetry && Model.Tabs.Any(t => Native.Visible(t) && !Native.IsZoomed(t.Handle) && !Native.Frame(t.Handle).Near(Slot(t), 2)))
            {
                LayoutWindows(retry: true);
                return;
            }
            lastSeen = box;
            if (Model.Paired && (TooBig(Model.Main) || TooBig(Model.Other)))
            {
                Model.Unpair();
                LayoutWindows();
                desk.Tip(T("应用最小尺寸超出分屏空间，请放大分组后重试。", "A window cannot fit. Enlarge the group and try again."));
            }
            return;
        }
        if (!focus.Valid || box.Near(lastSeen, 1)) return;
        lastSeen = box;
        // External keyboard Snap and moving between monitors can both happen
        // without a pointer event. Never add the strip outside the Snap zone.
        if (screen.NewSnap(box, Slot(active), Native.IsWindowArranged(active.Handle))) Model.Move(box.Fit(screen.Work));
        else if (!Model.Paired) Model.Move(screen.FromContent(box));
        else Model.Move(Parts.FollowPane(Model.Outer, Slot(active), box, Model.Split!.Value).Fit(screen.Work));
        LayoutWindows();
    }

    bool TooBig(WindowId id)
    {
        if (!Native.Visible(id)) return false;
        var b = Native.Frame(id.Handle);
        var dest = Slot(id);
        return b.W > dest.W + 4 || b.H > dest.H + 4;
    }
    public void Dispose()
    {
        if (Disposed) return;
        Disposed = true;
        bar.Close();
        divider.Close();
        foreach (var t in placedMinimized)
            if (Native.Alive(t) && Native.IsIconic(t.Handle)) Native.ShowInactive(t);
        placedMinimized.Clear();
    }
}
