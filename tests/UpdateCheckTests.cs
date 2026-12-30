using CommandRemoteDesktop;

[Collection("folder")]
public sealed class UpdateCheckTests : IDisposable
{
    readonly string before = Log.Folder, root = Path.Combine(Path.GetTempPath(), "crd-test-" + Guid.NewGuid().ToString("N"));
    static readonly DateTime Today = new(2027, 1, 10, 12, 0, 0, DateTimeKind.Utc);
    int questions;
    public UpdateCheckTests() { Log.Folder = Path.Combine(root, "app"); }
    public void Dispose() { Log.Folder = before; if (Directory.Exists(root)) Directory.Delete(root, true); }
    Task<string?> Lookup(DateTime moment, string? tag, string current = "0.0.21") =>
        UpdateCheck.Lookup(current, moment, () => { questions++; return Task.FromResult(tag == null ? null : $"{{\"tag_name\":\"{tag}\"}}"); });

    [Theory]
    [InlineData("{\"tag_name\":\"v0.0.22\"}", "0.0.22")]
    [InlineData("{\"tag_name\":\"v1.2.3-beta\"}", null)]
    [InlineData("{\"tag_name\":\"clique aqui\"}", null)]
    [InlineData("{\"tag_name\":7}", null)]
    [InlineData("{\"message\":\"Not Found\"}", null)]
    [InlineData("[]", null)]
    [InlineData("<html>", null)]
    [InlineData(null, null)]
    public void OnlyAcceptsAVersionNumber(string? json, string? wants) => Assert.Equal(wants, UpdateCheck.Number(json));

    [Fact]
    public async Task AsksOnceADayAndRemembersTheAnswer()
    {
        Assert.Equal("0.0.22", await Lookup(Today, "v0.0.22"));
        Assert.Equal("0.0.22", await Lookup(Today.AddHours(23), "v0.0.23")); Assert.Equal(1, questions);
        Assert.Equal("0.0.23", await Lookup(Today.AddHours(25), "v0.0.23")); Assert.Equal(2, questions);
        Assert.Null(await Lookup(Today.AddHours(26), null, "0.0.23")); // already updated
    }
    [Fact] public async Task SameOrOlderDoesNotNotify() { Assert.Null(await Lookup(Today, "v0.0.21")); Assert.Null(await Lookup(Today.AddDays(2), "v0.0.9")); }
    [Fact] public async Task NoAnswerStaysQuietUntilTheNextDay() { Assert.Null(await Lookup(Today, null)); Assert.Null(await Lookup(Today.AddHours(1), "v0.0.22")); Assert.Equal(1, questions); }
    [Fact] public async Task ClockThatWentBackAsksAgain() { await Lookup(Today.AddYears(5), null); Assert.Equal("0.0.22", await Lookup(Today, "v0.0.22")); }

    [Fact]
    public async Task WhenOffItAsksNothing()
    {
        var c = Config.Read(); Assert.True(c.NotifyVersion); c.NotifyVersion = false; c.Save();
        Assert.Null(await Lookup(Today, "v0.0.22")); Assert.Equal(0, questions);
    }
    [Fact]
    public async Task DoesNotEraseAMacSavedMeanwhile()
    {
        await UpdateCheck.Lookup("0.0.21", Today, () => { var c = Config.Read(); c.Macs.Add(new SavedMac { Address = "mac1" }); c.Save(); return Task.FromResult<string?>("{\"tag_name\":\"v0.0.22\"}"); });
        Assert.Equal("mac1", Assert.Single(Config.Read().Macs).Address);
    }
}
