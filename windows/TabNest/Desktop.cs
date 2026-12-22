using System.Windows.Threading;
using static TabNest.UI;

namespace TabNest;

internal sealed partial class Desktop : IDisposable
{
    readonly List<Session> sessions = [];
    readonly DispatcherTimer timer;
    readonly Native.EventProc hookCallback;
    readonly List<nint> hooks = [];
    readonly Action<string> notify;
    Surface? preview;
    MergeGesture? gesture;
    Picker? picker;
    bool held, ticking, queued, disposed, restricted;
    nint moveStart;
    long lastMessage;
    WindowId checkedTarget;
    bool targetRestricted;
    public IReadOnlyList<Session> Sessions => sessions;
    public bool DraggingSurface => sessions.Any(g => g.Dragging);
    public WindowId PressedWindow => gesture?.Source ?? default;

    public Desktop(Action<string> notify, bool monitor = true)
    {
        this.notify = notify;
        timer = new DispatcherTimer(DispatcherPriority.Input) { Interval = TimeSpan.FromMilliseconds(48) };
        timer.Tick += (_, _) => Tick();
        hookCallback = OnEvent;
        if (!monitor) return;
        LoadSettings();
        Watch(Native.MoveStart, Native.MoveEnd);
        Watch(Native.Foreground, Native.Foreground);
        Watch(0x16, 0x17); // minimize start/end
        Watch(Native.Location, Native.Location);
        timer.Start();
    }
    void Watch(uint first, uint last)
    {
        // Out-of-context hooks are delivered on this dispatcher. The timer also
        // observes custom window movers which do not send MOVESIZESTART.
        var h = Native.SetWinEventHook(first, last, 0, hookCallback, 0, 0, 2);
        if (h != 0) hooks.Add(h);
    }
    void OnEvent(nint hook, uint kind, nint window, int obj, int child, uint thread, uint time)
    {
        if (disposed || window == 0 || obj != 0 || child != 0) return;
        if (kind == Native.Location && window != PressedWindow.Handle &&
            (!Native.MouseDown && sessions.All(s => s.Model.Active.Handle != window))) return;
        if (kind == Native.MoveStart) moveStart = window;
        if (queued || ticking) return;
        queued = true;
        timer.Dispatcher.BeginInvoke(DispatcherPriority.Input, new Action(() => { queued = false; Tick(); }));
    }

    void Tick()
    {
        if (disposed || ticking) return;
        ticking = true;
        try
        {
            bool down = Native.MouseDown;
            var now = Environment.TickCount64;
            if (down || held) Track(down, now);
            held = down;
            moveStart = 0;
            var front = Native.GetForegroundWindow();
            foreach (var group in sessions.ToArray()) group.Poll(front, down, now);
            if (!down) AutoGroup(now);
            var interval = TimeSpan.FromMilliseconds(down ? 15 : sessions.Count == 0 ? 48 : 65);
            if (timer.Interval != interval) timer.Interval = interval;
        }
        finally { ticking = false; }
    }

    void Track(bool down, long now)
    {
        var p = Native.CursorPos;
        if (down && (!held || (moveStart != 0 && gesture == null)) && !DraggingSurface)
        {
            var h = moveStart != 0 ? moveStart : Native.RootUnderMouse();
            var id = Native.Id(h);
            if (!Native.Eligible(id)) return;
            var box = Native.Frame(h);
            gesture = new(id, p, box, Native.Screen(box).Dpi, Native.IsZoomed(h) || Native.IsWindowArranged(h));
            restricted = Native.Elevated(id);
            targetRestricted = false;
            checkedTarget = default;
        }
        var drag = gesture;
        if (drag == null) return;
        bool shift = Native.Down(0x10 + Options.Modifier), escape = Native.Down(0x1b);
        var src = drag.Source;
        if (DraggingSurface || escape || !Native.Visible(src)) drag.Cancel();
        if (down)
        {
            var frame = Native.Frame(src.Handle);
            drag.Observe(p, frame, Native.Screen(frame).Dpi, escape);
            var over = drag.Moving && !drag.Cancelled && shift ? Target(src, p) : default;
            if (over != checkedTarget)
            {
                checkedTarget = over;
                targetRestricted = over.Valid && Native.Elevated(over);
            }
            if (over.Valid && (restricted || targetRestricted))
            {
                Tip(T("该窗口以管理员权限运行，已跳过。", "Skipped a window running as administrator."));
                over = default;
            }
            drag.Hover(over, shift, now, Options.Delay);
            if (drag.Preview)
            {
                var g = Owner(over);
                (preview ??= Surface.Preview()).At(g?.Model.Outer ?? Native.Frame(over.Handle));
            }
            else preview?.HideLayer();
        }
        else
        {
            gesture = null;
            preview?.HideLayer();
            if (drag.Preview && drag.CanDrop(Target(src, p), shift)) Join(drag.Target, src);
        }
    }

    WindowId Target(WindowId src, Pixel p)
    {
        var group = Owner(src);
        // A pointer over the moving window is expected. Search behind it using
        // desktop z-order, excluding all the aligned members in its group.
        return Native.Target(p, group?.Model.Tabs ?? new[] { src });
    }

    public void Tip(string message)
    {
        if (Environment.TickCount64 - lastMessage < 2600 && lastMessage != 0) return;
        lastMessage = Environment.TickCount64;
        notify(message);
    }

    public Session? Owner(WindowId id) => sessions.FirstOrDefault(s => s.Model.Tabs.Contains(id));
    public List<WindowId> Candidates() => Native.Windows().Where(t => Owner(t) == null).ToList();

    bool CanUse(WindowId id)
    {
        if (!Native.Eligible(id))
        {
            Tip(T("窗口已关闭、处于最小化或暂时不可用。", "Window was closed, minimized or is unavailable."));
            return false;
        }
        if (Native.Elevated(id))
        {
            Tip(T("已跳过以管理员身份运行的窗口。", "Skipped a window running as administrator."));
            return false;
        }
        return true;
    }

    public void Join(WindowId target, WindowId src)
    {
        if (target == src || !CanUse(target) || !CanUse(src)) return;
        var existing = Owner(target);
        var incoming = Owner(src);
        if (incoming != null && existing == incoming) return;
        var items = incoming?.Model.Tabs.ToArray() ?? [src];
        if (incoming != null) Forget(incoming);
        if (existing != null) existing.Adopt(items, src);
        else Create(new[] { target }.Concat(items), src);
    }

    public void Pick(Session? addTo = null)
    {
        if (picker != null) { picker.Close(); picker = null; }
        var form = new Picker(this, addTo);
        form.Closed += (_, _) => { if (picker == form) picker = null; };
        picker = form;
        form.Show();
        form.Activate();
    }

    public bool FromPicker(WindowId[] ids, Session? addTo)
    {
        if (addTo?.Disposed == true) return false;
        var usable = ids.Where(t => Owner(t) == null && CanUse(t)).Distinct().ToArray();
        if (usable.Length < (addTo == null ? 2 : 1)) return false;
        if (addTo != null) addTo.Adopt(usable, usable[0]);
        else Create(usable, usable[0]);
        return true;
    }

    void Create(IEnumerable<WindowId> ids, WindowId selected, string? autoApp = null)
    {
        var tabs = ids.Distinct().ToArray();
        if (tabs.Length < 2) return;
        var anchor = tabs[0].Handle;
        var first = Native.Frame(anchor);
        var screen = Screen(first);
        var outer = Native.IsZoomed(anchor) ? screen.Work : screen.ForWindow(first, Native.IsWindowArranged(anchor));
        var session = new Session(this, new Group(tabs, outer)) { AutoApp = autoApp };
        sessions.Add(session);
        session.Present(selected, autoApp == null);
    }

    public bool Transfer(Session sender, WindowId id, Pixel cursor)
    {
        var other = sessions.FirstOrDefault(g => g != sender && g.HasStrip(cursor));
        if (other == null) return false;
        sender.Remove(id);
        other.Adopt([id], id);
        return true;
    }

    public void Forget(Session group)
    {
        if (sessions.Remove(group)) group.Dispose();
    }
    public void DissolveAll()
    {
        foreach (var g in sessions.ToArray()) g.Dissolve();
    }
    public void Dispose()
    {
        if (disposed) return;
        disposed = true;
        timer.Stop();
        foreach (var h in hooks) Native.UnhookWinEvent(h);
        hooks.Clear();
        preview?.Close();
        picker?.Close();
        settings?.Close();
        // The WPF dispatcher may already have closed all surfaces. Do not
        // re-show any of them or move external windows on application exit.
        foreach (var group in sessions.ToArray()) Forget(group);
    }
}
