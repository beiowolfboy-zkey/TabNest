using TabNest.Core;

var a = new WindowId(101, 7);
var b = new WindowId(102, 8);
var c = new WindowId(103, 7);
Box frame = new(20, 60, 1000, 700);
var mouse = new Pixel(40, 80);
var screen = new ScreenBox(new(-1920, 100, 1920, 1040), new(-1920, 100, 1920, 1080), 144);
int count = 0;
void Check(bool ok, string name)
{
    if (!ok) throw new Exception("FAIL: " + name);
    Console.WriteLine("PASS " + name);
    count++;
}
MergeGesture Drag() => new(a, mouse, frame, 96, false);
var d = Drag();
d.Observe(new(600, 300), frame, 96, false);
d.Hover(b, true, 1, 0);
Check(!d.Preview, "selection does not merge");
d = Drag();
d.Observe(new(100, 80), new(80, 60, 940, 700), 96, false);
d.Hover(b, true, 1, 0);
Check(d.Cancelled && !d.Preview, "left edge resize cannot merge");
d = Drag();
d.Observe(new(140, 150), frame.Shift(100, 70), 96, false);
d.Hover(b, false, 5);
Check(d.Moving && !d.Preview, "translation alone does not merge");
d.Hover(b, true, 100);
d.Hover(b, true, 249);
Check(!d.Preview, "default delay is at least 150 ms after late Shift");
d.Hover(b, true, 250);
Check(d.CanDrop(b, true), "same target after 150 ms");
Check(!d.CanDrop(c, true) && !d.CanDrop(b, false), "reject target change or Shift release at mouse-up");
d.Hover(c, true, 251);
Check(!d.Preview, "switch restarts clock");
d.Hover(c, true, 401);
Check(d.Preview, "new target matures");
d.Hover(c, false, 402);
d.Hover(c, true, 412);
Check(!d.Preview, "releasing and re-pressing Shift restarts clock");
d.Hover(a, true, 600, 0);
Check(!d.Preview, "never merge with self");
d.Hover(b, true, 700, 0);
Check(d.Preview, "zero delay");
d.Observe(mouse, frame, 96, true);
d.Hover(c, true, 1200, 0);
Check(!d.Preview && d.Cancelled, "Esc cancels entire drag");
d = new(a, mouse, frame, 96, true);
d.Observe(new(160, 140), new(120, 120, 620, 480), 96, false);
Check(d.Moving, "dragging down maximized title restores before move");
d = Drag();
d.Observe(new(-100, 200), new(-160, 170, 1500, 1050), 144, false);
Check(d.Moving, "mixed DPI translation");
d = Drag();
d.Observe(new(210, 80), frame.Shift(60, 0), 96, false);
Check(!d.Moving, "a single unrelated offset cannot trigger a merge");
d.Observe(new(270, 80), frame.Shift(140, 0), 96, false);
Check(d.Moving, "two translated samples allow compositor lag on a quick drag");
d = Drag();
d.Observe(new(250, 80), frame.Shift(40, 0), 96, false);
d.Observe(new(320, 80), frame.Shift(40, 0), 96, false);
Check(!d.Moving, "stationary window does not pass the delayed-frame check");
var g = new Group([a, b, a], frame);
g.Add(c); g.Add(b);
Check(g.Tabs.SequenceEqual([a, b, c]), "distinct window IDs including same-process windows");
g.Pair(b, Axis.Across);
g.Select(b);
Check(g.Main == a && g.Other == b && g.Active == b, "focus other pane without swapping");
g.Select(c);
Check(g.Other == c && g.Main == a, "new tab replaces focused pane");
g.Reorder(c, 0);
Check(g.Tabs.SequenceEqual([c, a, b]) && g.Other == c, "reorder does not change split");
g.Remove(a);
Check(g.Main == c && g.Active == c && !g.Paired, "closing first pane promotes focused pane");
g.Select(b); g.Remove(b);
Check(g.Active == c && g.Tabs.Count == 1, "detach to single remaining tab");
g = new Group([a, b, c], frame);
g.Pair(b, Axis.Down); g.Select(b); g.Remove(b);
Check(g.Main == a && !g.Paired, "closing active second pane unpairs");
Box work = new(0, 0, 1920, 1040);
g.Zoom(work);
Check(g.Outer == work, "zoom uses work area");
g.Zoom(work);
Check(g.Outer == frame, "double zoom restores");
g.Zoom(work); g.Move(frame.Shift(5, 10));
Check(g.RestoreBox == null, "move clears old zoom target");
var zone = new Box(-1920, 100, 960, 1040);
var snap = screen.ForWindow(zone, true);
var l = Layout.Make(snap, screen.Bar, screen.Gap, null, .5);
Check(snap == zone && l.Strip.H == 45 && l.Main == new Box(-1920, 145, 960, 995), "Snap includes strip in left zone");
Check(screen.FromContent(l.Main) == zone, "ordinary window aligns to strip");
Check(screen.NewSnap(zone, frame, true), "late Snap wins over a stale positioning request");
Check(!screen.NewSnap(l.Main, l.Main, true), "native Snap flag alone cannot shrink the group again");
Check(!screen.NewSnap(zone, frame, false), "ordinary resize at the monitor edge is not Snap");
Check(!screen.NewSnap(zone.Shift(1, 0), zone, true), "one-pixel DPI drift does not retrigger Snap");
var horizontal = Layout.Make(frame, 30, 6, Axis.Across, .5);
var vertical = Layout.Make(frame, 30, 6, Axis.Down, .5);
Check(horizontal.FollowPane(frame, horizontal.Other, horizontal.Other.Shift(-90, 40), Axis.Across) == frame.Shift(-90, 40), "moving right pane moves group");
Check(horizontal.FollowPane(frame, horizontal.Other, horizontal.Other with { W = horizontal.Other.W + 70 }, Axis.Across) == frame with { W = frame.W + 70 }, "dragging right border extends both panes");
Check(vertical.FollowPane(frame, vertical.Main, vertical.Main with { Y = vertical.Main.Y + 30, H = vertical.Main.H - 30 }, Axis.Down) == frame with { Y = frame.Y + 30, H = frame.H - 30 }, "upper edge of vertical split respects header");
Check(vertical.FollowPane(frame, vertical.Other, vertical.Other with { H = vertical.Other.H + 90 }, Axis.Down) == frame with { H = frame.H + 90 }, "dragging lower border extends both panes");
Check(frame.WithBorders(new(0, 0, 1000, 700), new(-7, 0, 1014, 707)) == new Box(13, 60, 1014, 707), "compensate invisible borders");
Check(screen.Drag(frame, mouse, new(-900, 400), 96) == new Box(-930, 370, 1500, 1050), "DPI change anchors cursor");
Check(new Box(-3000, 0, 3000, 2000).Fit(screen.Work) == screen.Work, "clamp to negative origin work area");
Check(!zone.Contains(new(0, 100)) && zone.Contains(new(-1920, 100)), "half-open hit testing");
var widths = Layout.TabWidths(1700, [5, 150, 500]);
Check(widths.SequenceEqual([82d, 150d, 200d]), "short natural width and 200 cap");
widths = Layout.TabWidths(360, [82, 200, 220]);
Check(widths.SequenceEqual([82d, 139d, 139d]), "compress long tabs first");
var random = new Random(31);
for (int i = 0; i < 10000; i++)
{
    var box = new Box(random.Next(-5000, 5000), random.Next(-1800, 1800), random.Next(350, 4400), random.Next(300, 2600));
    int bar = random.Next(25, 90), gap = random.Next(4, 20);
    var axis = i % 2 == 0 ? Axis.Down : Axis.Across;
    var p = Layout.Make(box, bar, gap, axis, random.NextDouble());
    if (!p.Main.Valid || !p.Other.Valid || p.Strip.Bottom != p.Main.Y ||
        p.Other.Bottom != box.Bottom || p.Other.Right != box.Right ||
        (axis == Axis.Down ? p.Main.Bottom != p.Divider.Y || p.Divider.Bottom != p.Other.Y
                         : p.Main.Right != p.Divider.X || p.Divider.Right != p.Other.X) ||
        (long)p.Strip.W * p.Strip.H + p.Main.W * p.Main.H + p.Other.W * p.Other.H + p.Divider.W * p.Divider.H != (long)box.W * box.H ||
        p.RatioAt(new(-100000, -100000), axis) != .25 || p.RatioAt(new(100000, 100000), axis) != .75)
        throw new Exception($"Partition failed at {i}");
}
Check(true, "10,000 split layouts cover the frame without gaps or overlap");
Check(Preferences.AutoMembers([a], [], false).Length == 0, "wait for a second window");
Check(Preferences.AutoMembers([a, b], [], false).SequenceEqual([a, b]), "create automatic group");
Check(Preferences.AutoMembers([a, b], [a, b], false).Length == 0, "do not immediately regroup after dissolve");
Check(Preferences.AutoMembers([a, c], [a, b], true).SequenceEqual([c]), "only add new windows to an existing group");
var original = new Group([a, b, c], frame);
original.Select(b);
original.Pair(c, Axis.Down);
original.SetRatio(.65);
original.Select(c);
var snapshot = SavedGroup.Capture(original, id => id == b ? "Office" : "Chrome", Tint.Green);
var path = Path.Combine(Path.GetTempPath(), Guid.NewGuid() + ".json");
try
{
    File.WriteAllText(path, """{"Delay":400,"Theme":1,"AutoApps":["Chrome"]}""");
    var legacy = Preferences.Load(path);
    Check(legacy.Delay == 400 && legacy.TabHeight == 30 && legacy.MaxWidth == 200 && legacy.Transparency == 10,
        "Preview 2 settings get the new defaults");
    var custom = legacy with { Delay = 153, Transparency = 47, TabHeight = 42, MaxWidth = 321, ButtonsRight = true };
    custom.Save(path);
    var actual = Preferences.Load(path);
    Check(actual.Delay == 153 && actual.Transparency == 47 && actual.MaxWidth == 321 && actual.ButtonsRight,
        "settings accept intermediate values");
    var scaled = screen with { TabHeight = actual.TabHeight };
    Check(scaled.Bar == 63 && scaled.FromContent(new(-1500, 250, 600, 500)).Y == 187,
        "custom height uses monitor DPI");
    Check(Layout.TabWidths(900, [120, 500], actual.MaxWidth).SequenceEqual([120d, 321d]), "custom tab width cap");
    foreach (var invalid in new[] { custom with { Delay = 1001 }, custom with { TabHeight = 25 },
        custom with { MaxWidth = 361 }, custom with { Transparency = -1 }, custom with { Modifier = 3 } })
    {
        invalid.Save(path);
        try { Preferences.Load(path); throw new Exception("accepted out-of-range settings"); }
        catch (InvalidDataException) { }
    }
    Check(true, "reject settings outside slider limits");
    var prefs = new Preferences { Theme = Theme.Dark, AutoApps = ["Chrome"], Saved = [snapshot] };
    prefs.Save(path);
    (prefs with { Delay = 400 }).Save(path);
    var read = Preferences.Load(path);
    Check(read.Delay == 400 && read.Theme == Theme.Dark && read.AutoApps.Single() == "Chrome", "settings round trip");
    var saved = read.Saved.Single();
    var restored = saved.Restore([(b, "office"), (a, "chrome"), (c, "Chrome")], screen.Work);
    Check(restored != null && restored.Tabs.SequenceEqual([a, b, c]) && restored.Main == b &&
        restored.Active == c && restored.Other == c && restored.Split == Axis.Down && restored.Ratio == .65 &&
        restored.Outer == frame.Fit(screen.Work) && saved.Color == Tint.Green, "restore split, color, focus and monitor fit");
    Check(saved.Restore([(a, "Chrome"), (b, "Office")], frame) == null, "missing window skips whole group");
    Check(saved.Restore([(a, "Chrome"), (b, "Office"), (c, "Chrome"), (new WindowId(104, 8), "Office")], frame) == null,
        "ambiguous extra window skips whole group");
    (prefs with { Saved = [snapshot with { Main = 99 }] }).Save(path);
    try { Preferences.Load(path); throw new Exception("accepted bad tab index"); }
    catch (InvalidDataException) { Check(true, "invalid saved group rejected"); }
}
finally { File.Delete(path); }
Console.WriteLine($"{count} checks passed.");
