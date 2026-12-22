using System.IO;
using Microsoft.Win32;

namespace TabNest;

internal static class LoginStart
{
    const string Run = @"Software\Microsoft\Windows\CurrentVersion\Run";
    const string Name = "TabNest";

    public static string? Read()
    {
        using var key = Registry.CurrentUser.OpenSubKey(Run);
        return key?.GetValue(Name) as string;
    }

    public static string Command => $"\"{Environment.ProcessPath ?? throw new IOException("Missing executable path")}\"";

    public static void Set(bool enabled)
    {
        using var key = Registry.CurrentUser.CreateSubKey(Run);
        Write(key, enabled);
    }

    internal static void Write(RegistryKey key, bool enabled)
    {
        if (enabled)
        {
            if (Command.Length > 260) throw new IOException(UI.T("请将程序移到更短的路径。", "Move TabNest to a shorter path."));
            key.SetValue(Name, Command, RegistryValueKind.String);
        }
        else key.DeleteValue(Name, throwOnMissingValue: false);
    }
}
