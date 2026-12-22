namespace TabNest.Core;

// A merge needs evidence of actual window translation, not just a held mouse
// button (selection, scrolling and resizing are all common false positives).
public sealed class MergeGesture(WindowId source, Pixel start, Box initial, int dpi, bool maximized)
{
    public WindowId Source { get; } = source;
    public bool Moving { get; private set; }
    public bool Cancelled { get; private set; }
    public WindowId Target { get; private set; }
    public bool Preview { get; private set; }
    long since;
    Pixel? lastOrigin;

    public void Observe(Pixel cursor, Box current, int newDpi, bool escape)
    {
        if (Cancelled || escape || !current.Valid) { Cancel(); return; }
        if (Moving) return;
        int threshold = Math.Max(3, (int)Math.Round(4 * dpi / 96.0));
        bool changedSize = Math.Abs(current.W - initial.W) > 2 || Math.Abs(current.H - initial.H) > 2;
        if (changedSize && newDpi == dpi && !maximized) { Cancel(); return; }
        if (!cursor.MovedFrom(start, threshold) ||
            !new Pixel(initial.X, initial.Y).MovedFrom(new(current.X, current.Y), 2)) return;
        // The compositor can lag the cursor by several frames. In that case
        // require another translated sample, not an exact pixel lock.
        if (!maximized && newDpi == dpi &&
            (Math.Abs(current.X - initial.X - (cursor.X - start.X)) > threshold * 6 ||
             Math.Abs(current.Y - initial.Y - (cursor.Y - start.Y)) > threshold * 6))
        {
            var point = new Pixel(current.X, current.Y);
            bool translated = lastOrigin is Pixel previous && previous.MovedFrom(point, 2);
            lastOrigin = point;
            if (!translated || !current.Inset(-threshold * 8).Contains(cursor)) return;
        }
        Moving = true;
    }

    public void Hover(WindowId target, bool shift, long now, int delay = 150)
    {
        if (!Moving || !shift || target == Source || !target.Valid || Cancelled) target = default;
        if (target != Target) { Target = target; since = now; }
        Preview = target.Valid && now - since >= Math.Clamp(delay, 0, 1000);
    }

    public bool CanDrop(WindowId underPointer, bool modifier) =>
        Preview && !Cancelled && modifier && Target == underPointer;

    public void Cancel()
    {
        Cancelled = true;
        Preview = false;
        Target = default;
    }
}
