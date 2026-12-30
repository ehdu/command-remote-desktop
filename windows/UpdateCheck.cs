using System.Diagnostics;
using System.Text.Json;

namespace CommandRemoteDesktop;

/// New version notice: asks GitHub at most once a day. Only tells and opens the page; never downloads or installs anything.
/// The request carries no data about this computer or the Macs. Can be turned off under App.
static class UpdateCheck
{
    const string Repository = "ehdu/command-remote-desktop";
    static readonly TimeSpan Gap = TimeSpan.FromDays(1);

    /// The new version, or null. `read` returns GitHub's answer; null = it failed, and it tries again tomorrow.
    public static async Task<string?> Lookup(string current, DateTime now, Func<Task<string?>> read)
    {
        var c = Config.Read();
        if (!c.NotifyVersion) return null;
        // A clock that went back in time must not silence the notice forever.
        if (c.VersionCheckedAt > now || now - c.VersionCheckedAt >= Gap)
        {
            var got = Number(await read());
            c = Config.Read(); // meanwhile, another window may have saved
            if (!c.NotifyVersion) return null;
            c.VersionCheckedAt = now;
            if (got != null) c.LatestVersionSeen = got;
            c.Save();
        }
        return Version.TryParse(c.LatestVersionSeen, out var fresh) && Version.TryParse(current, out var isOn) && fresh > isOn ? c.LatestVersionSeen : null;
    }

    /// {"tag_name":"v0.0.21"} -> "0.0.21". Anything else is ignored: the text ends up on the screen.
    public static string? Number(string? json)
    {
        if (json == null) return null;
        try
        {
            using var d = JsonDocument.Parse(json);
            if (d.RootElement.ValueKind != JsonValueKind.Object || !d.RootElement.TryGetProperty("tag_name", out var t) || t.ValueKind != JsonValueKind.String) return null;
            return Version.TryParse(t.GetString()!.TrimStart('v'), out var v) && v.Build >= 0 && v.Revision < 0 ? v.ToString(3) : null;
        }
        catch (JsonException) { return null; }
    }

    public static async Task<string?> AskGitHub()
    {
        try
        {
            using var h = new HttpClient { Timeout = TimeSpan.FromSeconds(10), MaxResponseContentBufferSize = 1_000_000 };
            h.DefaultRequestHeaders.UserAgent.ParseAdd("CommandRemoteDesktop"); // GitHub requires a name
            return await h.GetStringAsync($"https://api.github.com/repos/{Repository}/releases/latest");
        }
        catch (Exception e) when (e is HttpRequestException or OperationCanceledException) { Log.Write("new version: " + e.Message); return null; }
    }

    /// Fixed address, and not one that came in the answer.
    public static void OpenPage()
    {
        try { Process.Start(new ProcessStartInfo($"https://github.com/{Repository}/releases/latest") { UseShellExecute = true })?.Dispose(); }
        catch (System.ComponentModel.Win32Exception e) { Log.Write("new version: " + e.Message); }
    }
}
