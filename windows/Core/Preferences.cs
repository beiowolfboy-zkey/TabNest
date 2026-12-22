using System.Text.Json;

namespace TabNest.Core;

public enum Theme { System, Light, Dark }
public enum Tint { Slate, Blue, Green, Purple, Rose }

public sealed record SavedGroup(string[] Apps, Box Frame, int Main, int Other, int Active,
    Axis? Split, double Ratio, Tint Color)
{
    public static SavedGroup Capture(Group group, Func<WindowId, string> app, Tint color)
    {
        var tabs = group.Tabs.ToList();
        return new(tabs.Select(app).ToArray(), group.Outer, tabs.IndexOf(group.Main),
            tabs.IndexOf(group.Other), tabs.IndexOf(group.Active), group.Split, group.Ratio, color);
    }

    public bool Valid() => Apps is { Length: >= 2 } && !Apps.Any(string.IsNullOrWhiteSpace)
        && Frame.W is >= 160 and <= 100000 && Frame.H is >= 80 and <= 100000
        && Math.Abs((long)Frame.X) <= 1000000 && Math.Abs((long)Frame.Y) <= 1000000
        && Main >= 0 && Main < Apps.Length && Enum.IsDefined(Color)
        && Ratio is >= .25 and <= .75
        && (Split is Axis axis ? Enum.IsDefined(axis) && Other >= 0 && Other < Apps.Length && Other != Main : Other == -1)
        && (Active == Main || (Other >= 0 && Active == Other));

    public Group? Restore(IEnumerable<(WindowId Id, string App)> candidates, Box work)
    {
        var byApp = candidates.ToLookup(x => x.App, StringComparer.OrdinalIgnoreCase);
        foreach (var needed in Apps.GroupBy(x => x, StringComparer.OrdinalIgnoreCase))
            if (byApp[needed.Key].Count() != needed.Count()) return null;
        var available = byApp.ToDictionary(g => g.Key, g => new Queue<WindowId>(g.Select(x => x.Id)),
            StringComparer.OrdinalIgnoreCase);
        var tabs = Apps.Select(app => available[app].Dequeue()).ToArray();
        var model = new Group(tabs, Frame.Fit(work));
        model.Select(tabs[Main]);
        if (Split is Axis axis)
        {
            model.Pair(tabs[Other], axis);
            model.SetRatio(Ratio);
            model.Select(tabs[Active]);
        }
        return model;
    }
}

public sealed record Preferences
{
    public Theme Theme { get; init; }
    public Tint Color { get; init; }
    public int Delay { get; init; } = 150;
    public int Transparency { get; init; } = 10;
    public int TabHeight { get; init; } = 30;
    public int MaxWidth { get; init; } = 200;
    public bool Bold { get; init; }
    public bool ButtonsRight { get; init; }
    public int AutoWidth { get; init; } = 300;
    public int Modifier { get; init; }
    public bool ShowPicker { get; init; } = true;
    public string[] AutoApps { get; init; } = [];
    public SavedGroup[] Saved { get; init; } = [];

    public static WindowId[] AutoMembers(WindowId[] candidates, HashSet<WindowId> seen, bool hasGroup)
    {
        var fresh = candidates.Where(id => !seen.Contains(id)).ToArray();
        if (hasGroup) return fresh;
        return fresh.Length > 0 && candidates.Length >= 2 ? candidates : [];
    }

    public static Preferences Load(string path)
    {
        var p = JsonSerializer.Deserialize<Preferences>(File.ReadAllText(path));
        if (p == null || !Enum.IsDefined(p.Theme) || !Enum.IsDefined(p.Color) || p.Delay is < 0 or > 1000
            || p.Transparency is < 0 or > 100 || p.TabHeight is < 26 or > 42 || p.MaxWidth is < 110 or > 360
            || p.AutoWidth is < 120 or > 1200 || p.Modifier is < 0 or > 2
            || p.AutoApps == null || p.AutoApps.Any(string.IsNullOrWhiteSpace)
            || p.Saved == null || p.Saved.Any(g => g == null || !g.Valid()))
            throw new InvalidDataException("Invalid TabNest settings");
        return p;
    }

    public void Save(string path)
    {
        Directory.CreateDirectory(Path.GetDirectoryName(path)!);
        File.WriteAllText(path + ".tmp", JsonSerializer.Serialize(this));
        File.Move(path + ".tmp", path, true);
    }
}
