namespace TabNest.Core;

public readonly record struct WindowId(nint Handle, uint Process)
{
    public bool Valid => Handle != 0 && Process != 0;
}

public sealed class Group
{
    readonly List<WindowId> tabs;
    public IReadOnlyList<WindowId> Tabs => tabs;
    public WindowId Main { get; private set; }
    public WindowId Other { get; private set; }
    public WindowId Active { get; private set; }
    public Axis? Split { get; private set; }
    public double Ratio { get; private set; } = .5;
    public Box Outer { get; private set; }
    public Box? RestoreBox { get; private set; }
    public bool Paired => Split.HasValue;

    public Group(IEnumerable<WindowId> windows, Box outer)
    {
        tabs = windows.Where(x => x.Valid).Distinct().ToList();
        if (tabs.Count < 2 || !outer.Valid) throw new ArgumentException("Expected two windows and a visible frame.");
        Active = Main = tabs[0];
        Outer = outer;
    }

    public void Add(WindowId id)
    {
        if (id.Valid && !tabs.Contains(id)) tabs.Add(id);
    }

    public void Select(WindowId id)
    {
        if (!tabs.Contains(id)) return;
        // Moving keyboard focus between visible panes must not swap them.
        if (id != Main && id != Other)
        {
            if (Paired && Active == Other) Other = id;
            else Main = id;
        }
        Active = id;
    }

    public void Pair(WindowId next, Axis axis)
    {
        if (!tabs.Contains(next) || next == Active) return;
        Main = Active;
        Other = next;
        Split = axis;
        Ratio = .5;
    }

    public void Unpair()
    {
        Main = Active;
        Other = default;
        Split = null;
        Ratio = .5;
    }

    public void SetRatio(double ratio) => Ratio = Math.Clamp(ratio, .25, .75);

    public void Remove(WindowId id)
    {
        if (!tabs.Remove(id)) return;
        if (Active == id)
            Active = Paired ? (id == Main ? Other : Main) : tabs.FirstOrDefault();
        if (Main == id || Other == id) Unpair();
    }

    public void Reorder(WindowId id, int to)
    {
        if (tabs.Remove(id)) tabs.Insert(Math.Clamp(to, 0, tabs.Count), id);
    }

    public void Move(Box frame)
    {
        if (!frame.Valid) return;
        Outer = frame;
        RestoreBox = null;
    }

    public void Zoom(Box work)
    {
        if (RestoreBox is Box previous) Move(previous.Fit(work));
        else { RestoreBox = Outer; Outer = work; }
    }
}
