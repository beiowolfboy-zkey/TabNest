using System.IO;
using static TabNest.UI;

namespace TabNest;

internal sealed partial class Desktop
{
    static readonly string SettingsPath = Path.Combine(Environment.GetFolderPath(
        Environment.SpecialFolder.LocalApplicationData), "TabNest", "settings.json");
    public Preferences Options { get; private set; } = new();
    SettingsWindow? settings;
    public ScreenBox Screen(Box frame) => Native.Screen(frame) with { TabHeight = Options.TabHeight };
    public void ShowSettings(int? page = null)
    {
        if (settings == null)
        {
            settings = new SettingsWindow(this);
            settings.Closed += (_, _) => settings = null;
        }
        settings.Open(page);
    }

    bool readOnly;
    long nextScan;
    readonly HashSet<WindowId> seen = [];

    void LoadSettings()
    {
        try { Options = Preferences.Load(SettingsPath); }
        catch (FileNotFoundException) { }
        catch (DirectoryNotFoundException) { }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException or InvalidDataException or System.Text.Json.JsonException)
        {
            readOnly = true;
            notify(T("设置读取失败，已保留原文件。", "Cannot read settings. Original file preserved."));
        }
    }

    public bool Update(Preferences value, bool preview = false)
    {
        if (readOnly)
        {
            notify(T("请检查 settings.json 后重启。", "Check settings.json and restart."));
            return false;
        }
        try { if (!preview) value.Save(SettingsPath); }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException)
        {
            notify(T("无法写入设置。", "Cannot save settings."));
            return false;
        }
        if (Options == value) return true;
        bool resize = Options.TabHeight != value.TabHeight;
        Options = value;
        foreach (var session in sessions)
        {
            session.RefreshStyle();
            if (resize) session.Settle();
        }
        return true;
    }

    static string AppName(WindowId id)
    {
        try
        {
            using var process = System.Diagnostics.Process.GetProcessById((int)id.Process);
            return process.ProcessName;
        }
        catch (Exception e) when (e is ArgumentException or InvalidOperationException or System.ComponentModel.Win32Exception)
        { return ""; }
    }

    public IEnumerable<string> Apps() => Options.AutoApps.Concat(Native.Windows().Select(AppName))
        .Where(s => s.Length > 0).Distinct(StringComparer.OrdinalIgnoreCase).Order(StringComparer.OrdinalIgnoreCase);

    public static readonly string[] Modifiers = ["Shift", "Ctrl", "Alt"];
    public string ModifierName => Modifiers[Options.Modifier];

    public bool Toggle(string app, bool enabled)
    {
        var apps = !enabled ? Options.AutoApps.Where(a => !a.Equals(app, StringComparison.OrdinalIgnoreCase)).ToArray()
            : Options.AutoApps.Append(app).ToArray();
        if (!Update(Options with { AutoApps = apps })) return false;
        if (enabled)
            seen.RemoveWhere(id => app.Equals(AppName(id), StringComparison.OrdinalIgnoreCase));
        return true;
    }

    bool WideEnough(Box frame) => frame.W >= Native.Screen(frame).Px(Options.AutoWidth);

    void AutoGroup(long now)
    {
        if (Options.AutoApps.Length == 0 || now < nextScan || picker != null || DraggingSurface) return;
        nextScan = now + 1500;
        seen.RemoveWhere(id => !Native.Alive(id));
        var windows = Candidates().Where(id => !Native.IsZoomed(id.Handle) && WideEnough(Native.Frame(id.Handle)))
            .GroupBy(AppName, StringComparer.OrdinalIgnoreCase);
        foreach (var batch in windows)
        {
            if (!Options.AutoApps.Contains(batch.Key, StringComparer.OrdinalIgnoreCase)) continue;
            var ids = batch.Where(id => !Native.Elevated(id)).ToArray();
            var existing = sessions.FirstOrDefault(s => s.AutoApp == batch.Key &&
                s.Model.Tabs.All(id => Native.Visible(id) && !Native.IsZoomed(id.Handle) && AppName(id) == batch.Key));
            var members = Preferences.AutoMembers(ids, seen, existing != null);
            if (members.Length == 0 || !members.All(CanUse)) continue;
            if (existing != null) existing.Adopt(members, existing.Model.Active, activate: false);
            else Create(members, members[0], batch.Key);
            seen.UnionWith(members);
        }
    }

    public void Save(Session session)
    {
        if (session.Disposed) return;
        var saved = SavedGroup.Capture(session.Model, AppName, session.Color);
        if (!saved.Valid()) { Tip(T("无法识别分组窗口。", "Cannot identify group windows.")); return; }
        if (Update(Options with { Saved = [.. Options.Saved, saved] }))
            notify(T("已保存，可从托盘恢复。", "Saved. Restore from the tray."));
    }

    public void Restore(SavedGroup saved)
    {
        var model = saved.Restore(Candidates().Select(id => (id, AppName(id))), Native.Screen(saved.Frame).Work);
        if (model == null)
        {
            notify(T("请确认每个应用可用的未分组窗口数与保存时一致。", "Match the saved window count for each app using ungrouped windows."));
            return;
        }
        if (!model.Tabs.All(CanUse)) return;
        var session = new Session(this, model) { Color = saved.Color };
        sessions.Add(session);
        session.Present(model.Active);
    }
}
