using System.Buffers.Binary;
using CommandRemoteDesktop;

/// Files from the Mac read by whoever pastes, without the Mac: the chunks are fed by hand.
public class StreamTests
{
    readonly List<uint> requests = []; int confirmedOnes, cleanups;
    MacStream Fresh(params (string, long, bool)[] items) => new(new FileList(7, [.. items.Select(i => new FileItem(i.Item1, i.Item2, i.Item3))]), requests.Add, _ => confirmedOnes++, () => cleanups++);
    static byte[] Piece(params byte[] d) { var p = new byte[4 + d.Length]; BinaryPrimitives.WriteUInt32BigEndian(p, 7); d.CopyTo(p, 4); return p; }
    static byte[] Read(MacStream f, int which, long location, int n) { var b = new byte[n]; int r = f.Read(which, location, b, n); return b[..r]; }

    [Fact]
    public async Task ReadsInOrderSkippingFolders()
    {
        var f = Fresh(("p", 0, true), ("p/a", 3, false), ("empty", 0, false), ("b", 2, false));
        var a = Task.Run(() => Read(f, 1, 0, 3));
        while (requests.Count == 0) await Task.Delay(5);
        Assert.True(f.DidArrive(Piece(1, 2, 3))); Assert.True(f.DidArrive(Piece(4, 5)));
        Assert.Equal([1, 2, 3], await a);
        Assert.Empty(Read(f, 2, 0, 10));
        Assert.Equal([4, 5], Read(f, 3, 0, 10));
        Assert.Equal([7u], requests); Assert.Equal(2, confirmedOnes); Assert.False(f.Moving);
    }

    [Fact]
    public async Task BreakingReleasesWhoeverWaits()
    {
        var f = Fresh(("a", 3, false));
        var a = Task.Run(() => Read(f, 0, 0, 3));
        while (requests.Count == 0) await Task.Delay(5);
        f.Break();
        await Assert.ThrowsAsync<IOException>(() => a.WaitAsync(TimeSpan.FromSeconds(5)));
    }

    [Fact]
    public async Task PastingAgainWaitsForWhatWasStillComing()
    {
        var f = Fresh(("a", 2, false));
        var a = Task.Run(() => Read(f, 0, 0, 1));
        while (requests.Count == 0) await Task.Delay(5);
        f.DidArrive(Piece(1, 2)); await a;
        f.Abandon(); Assert.Equal(1, cleanups);
        var b = Task.Run(() => Read(f, 0, 0, 2));
        while (requests.Count < 2) await Task.Delay(5);
        Assert.Equal(0u, requests[1]);
        f.DidArrive(Piece(9, 9));       // leftover of the previous request: ignored
        Assert.True(f.Cleaned()); Assert.Equal(7u, requests[2]);
        f.DidArrive(Piece(1, 2));
        Assert.Equal([1, 2], await b.WaitAsync(TimeSpan.FromSeconds(5)));
    }
}
