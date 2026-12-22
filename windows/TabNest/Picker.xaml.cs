using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using static TabNest.UI;

namespace TabNest;

internal sealed record Candidate(WindowId Id, string Title, ImageSource Icon)
{
    public override string ToString() => Title;
}

public partial class Picker : Window
{
    readonly Desktop desktop;
    readonly Session? addTo;
    int Minimum => addTo == null ? 2 : 1;

    internal Picker(Desktop desktop, Session? addTo)
    {
        this.desktop = desktop;
        this.addTo = addTo;
        InitializeComponent();
        Icon = Logo;
        Heading.Text = addTo == null ? T("新建分组", "New group") : T("添加窗口", "Add windows");
        Sub.Text = addTo == null ? T($"选择至少两个窗口，或按住 {desktop.ModifierName} 拖动窗口到另一个窗口上。",
            $"Select two or more windows, or hold {desktop.ModifierName} and drag one window over another.") :
            T("选择要加入当前标签栏的窗口。", "Select windows to add to this tab strip.");
        Caption.Text = T("可用窗口", "Available windows");
        Accept.Content = addTo == null ? T("创建分组", "Group windows") : T("添加", "Add");
        Cancel.Content = T("关闭", "Close");
        Reload.Content = T("刷新", "Refresh");
        Note.Text = T("关闭此窗口后，TabNest 会留在任务栏通知区域。单击图标可再次打开。",
            "TabNest stays in the notification area. Click its icon to reopen this window.");
        KeyDown += (_, e) => { if (e.Key == Key.Escape) Close(); };
        LoadApps();
    }

    void LoadApps()
    {
        var selected = Apps.SelectedItems.Cast<Candidate>().Select(c => c.Id).ToHashSet();
        var items = desktop.Candidates().Select(t => new Candidate(t, UI.Name(t), Native.Icon(t) ?? Logo)).ToList();
        Apps.ItemsSource = items;
        foreach (var item in items.Where(i => selected.Contains(i.Id))) Apps.SelectedItems.Add(item);
        Empty.Text = items.Count == 0 ? T("请先打开或还原应用窗口，再点击刷新。", "Open or restore your windows, then click Refresh.") : "";
        Update();
    }
    void Update()
    {
        int n = Apps.SelectedItems.Count;
        Accept.IsEnabled = n >= Minimum;
        Status.Text = T($"已选择 {n} 个窗口", $"{n} selected");
    }
    void Apps_SelectionChanged(object sender, SelectionChangedEventArgs e) { if (IsInitialized) Update(); }
    void Reload_Click(object sender, RoutedEventArgs e) => LoadApps();
    void Cancel_Click(object sender, RoutedEventArgs e) => Close();
    void Accept_Click(object sender, RoutedEventArgs e)
    {
        var ids = Apps.SelectedItems.Cast<Candidate>().Select(c => c.Id).ToArray();
        if (desktop.FromPicker(ids, addTo)) Close();
        else
        {
            LoadApps();
            Status.Text = T("窗口不可用，请重新选择。", "Unavailable. Select again.");
        }
    }
}
