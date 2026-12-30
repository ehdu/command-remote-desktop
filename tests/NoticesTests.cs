using System.Text.Json;
using CommandRemoteDesktop;

/// The .exe carries libraries by others inside it, and their license asks for the notice to go along.
public class NoticesTests
{
    [Fact]
    public void EveryLibraryInsideTheExeHasANotice()
    {
        using var r = new StreamReader(typeof(Connection).Assembly.GetManifestResourceStream("notices.txt")!);
        var notices = r.ReadToEnd();
        using var d = JsonDocument.Parse(File.ReadAllText(Path.Combine(AppContext.BaseDirectory, "Tests.deps.json")));
        var libs = d.RootElement.GetProperty("targets").EnumerateObject().SelectMany(t => t.Value.EnumerateObject()).ToDictionary(p => p.Name.Split('/')[0], p => p.Value);
        var remaining = new List<string>(); var seenOnes = new HashSet<string>();
        void Look(string name)
        {
            if (!libs.TryGetValue(name, out var l) || !l.TryGetProperty("dependencies", out var deps)) return;
            foreach (var x in deps.EnumerateObject().Where(x => seenOnes.Add(x.Name))) { if (!notices.Contains(x.Name)) remaining.Add(x.Name); Look(x.Name); }
        }
        Look(libs.Keys.First(k => k.StartsWith("Command")));
        Assert.Contains("NAudio.Core", seenOnes); // the list must not come empty
        Assert.Empty(remaining);
    }
}
