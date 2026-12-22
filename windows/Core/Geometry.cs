namespace TabNest.Core;

// Desktop coordinates are physical pixels. Negative monitor origins are valid.
public readonly record struct Pixel(int X, int Y)
{
    public bool MovedFrom(Pixel p, int threshold) =>
        Math.Abs(X - p.X) >= threshold || Math.Abs(Y - p.Y) >= threshold;
}

public readonly record struct Box(int X, int Y, int W, int H)
{
    public int Right => X + W;
    public int Bottom => Y + H;
    public bool Valid => W > 0 && H > 0;
    public Pixel Center => new(X + W / 2, Y + H / 2);
    public bool Contains(Pixel p) => p.X >= X && p.X < Right && p.Y >= Y && p.Y < Bottom;
    public Box Shift(int dx, int dy) => this with { X = X + dx, Y = Y + dy };
    public Box Inset(int n) => new(X + n, Y + n, W - n * 2, H - n * 2);
    public bool Near(Box b, int tolerance = 1) =>
        Math.Abs(X - b.X) <= tolerance && Math.Abs(Y - b.Y) <= tolerance &&
        Math.Abs(W - b.W) <= tolerance && Math.Abs(H - b.H) <= tolerance;
    public Box Fit(Box work)
    {
        var w = Math.Clamp(W, 1, work.W);
        var h = Math.Clamp(H, 1, work.H);
        return new(Math.Clamp(X, work.X, work.Right - w), Math.Clamp(Y, work.Y, work.Bottom - h), w, h);
    }

    // DWM excludes the invisible resize border, SetWindowPos includes it.
    public Box WithBorders(Box current, Box raw) =>
        new(X + raw.X - current.X, Y + raw.Y - current.Y, W + raw.W - current.W, H + raw.H - current.H);
}

public readonly record struct ScreenBox(Box Work, Box Monitor, int Dpi)
{
    public int Px(double dip) => (int)Math.Round(dip * Dpi / 96.0);
    public int TabHeight { get; init; } = 30;
    public int Bar => Px(TabHeight);
    public int Gap => Px(6);
    public Box FromContent(Box content) =>
        new Box(content.X, content.Y - Bar, content.W, content.H + Bar).Fit(Work);

    public Box Drag(Box original, Pixel origin, Pixel cursor, int originalDpi)
    {
        var scale = Dpi / (double)originalDpi;
        int S(int n) => (int)Math.Round(n * scale);
        return new(cursor.X - S(origin.X - original.X), cursor.Y - S(origin.Y - original.Y),
            S(original.W), S(original.H));
    }

    // The whole tab group must fit inside the Snap zone, including its strip.
    public Box ForWindow(Box visible, bool snapped) => snapped ? visible.Fit(Work) : FromContent(visible);

    // Snap may arrive after mouse-up. Do not mistake the bounds written by
    // TabNest itself for a fresh Snap and subtract the strip again.
    public bool NewSnap(Box visible, Box requested, bool arranged) =>
        arranged && !visible.Near(requested, 2) && visible.Valid &&
        (Math.Abs(visible.X - Work.X) < Px(10) || Math.Abs(visible.Y - Work.Y) < Px(10) ||
         Math.Abs(visible.Right - Work.Right) < Px(10) || Math.Abs(visible.Bottom - Work.Bottom) < Px(10));

    public bool FillsMonitor(Box visible) => visible.Near(Monitor, 1) && !visible.Near(Work, 1);
}

public enum Axis { Across, Down }
public readonly record struct Layout(Box Strip, Box Main, Box Other, Box Divider)
{
    public static Layout Make(Box outer, int bar, int gap, Axis? axis, double ratio)
    {
        bar = Math.Clamp(bar, 1, Math.Max(1, outer.H - 1));
        var strip = outer with { H = bar };
        var body = new Box(outer.X, outer.Y + bar, outer.W, outer.H - bar);
        if (axis == null) return new(strip, body, default, default);
        bool down = axis == Axis.Down;
        int total = (down ? body.H : body.W) - gap;
        if (total < 2) return new(strip, body, default, default);
        int first = Math.Clamp((int)Math.Round(total * Math.Clamp(ratio, .25, .75)), 1, total - 1);
        var a = down ? body with { H = first } : body with { W = first };
        var b = down ? body with { Y = a.Bottom + gap, H = total - first }
                     : body with { X = a.Right + gap, W = total - first };
        var seam = down ? body with { Y = a.Bottom, H = gap } : body with { X = a.Right, W = gap };
        return new(strip, a, b, seam);
    }

    public double RatioAt(Pixel p, Axis axis) => Math.Clamp(axis == Axis.Down
        ? (p.Y - Main.Y - Divider.H / 2.0) / Math.Max(1, Main.H + Other.H)
        : (p.X - Main.X - Divider.W / 2.0) / Math.Max(1, Main.W + Other.W), .25, .75);

    // Shared edges follow the source, while the far side of the other pane
    // stays anchored on resize. A pure translation moves both panes.
    public Box FollowPane(Box outer, Box source, Box next, Axis axis)
    {
        int dx = next.X - source.X, dy = next.Y - source.Y;
        int dw = next.W - source.W, dh = next.H - source.H;
        if (axis == Axis.Across && dw != 0)
        {
            if (source == Main) dw = -dx;
            else { dw += dx; dx = 0; }
        }
        if (axis == Axis.Down && dh != 0)
        {
            if (source == Main) dh = -dy;
            else { dh += dy; dy = 0; }
        }
        var changed = new Box(outer.X + dx, outer.Y + dy, outer.W + dw, outer.H + dh);
        int minimumWidth = axis == Axis.Across ? Divider.W + 2 : 1;
        int minimumHeight = Strip.H + (axis == Axis.Down ? Divider.H + 2 : 1);
        return changed.W >= minimumWidth && changed.H >= minimumHeight ? changed : outer;
    }

    // A tab keeps its natural width until it encounters the shared cap.
    public static double[] TabWidths(double available, ReadOnlySpan<double> desired, int maximum = 200)
    {
        if (desired.Length == 0) return [];
        var widths = desired.ToArray();
        for (int i = 0; i < widths.Length; i++) widths[i] = Math.Clamp(widths[i], 82, maximum);
        var remaining = Math.Max(0, available);
        var count = widths.Length;
        double cap = maximum;
        foreach (var width in widths.Order())
        {
            cap = remaining / count--;
            if (width >= cap) break;
            remaining -= width;
        }
        for (int i = 0; i < widths.Length; i++) widths[i] = Math.Min(widths[i], cap);
        return widths;
    }
}
