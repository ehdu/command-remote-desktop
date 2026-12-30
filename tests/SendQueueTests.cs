using CommandRemoteDesktop;

public class SendQueueTests
{
    static string Leaves(SendQueue f) { f.Finish(); var s = ""; while (f.Take() is { } p) s += (char)p[0]; return s; }
    static SendQueue Com(params (byte, char)[] items) { var f = new SendQueue(); foreach (var (t, c) in items) f.Put(t, [(byte)c]); return f; }

    [Fact] public void MouseAndKeyboardOvertakeFiles() =>
        Assert.Equal("12abc", Leaves(Com((Msg.FileStart, 'a'), (Msg.FileData, 'b'), (Msg.MoveTo, '1'), (Msg.FileEnd, 'c'), (Msg.Key, '2'))));
    [Fact] public void PasteDoesNotOvertakeTheCopiedText() =>
        Assert.Equal("at1b", Leaves(Com((Msg.FileData, 'a'), (Msg.TextColor, 't'), (Msg.FileData, 'b'), (Msg.Key, '1'))));
    [Fact] public void CancelDoesNotOvertakeTheCopy() =>
        Assert.Equal("abx", Leaves(Com((Msg.FileStart, 'a'), (Msg.FileData, 'b'), (Msg.FileCancel, 'x'))));

    [Fact]
    public void GoodbyeDoesNotWaitForFiles()
    {
        var f = Com((Msg.FileData, 'a'), (Msg.TextColor, 't'), (Msg.FileData, 'b'), (Msg.Quit, 's'));
        f.Finish(dropFiles: true);
        Assert.Equal("ts", Leaves(f));
    }

    [Fact]
    public async Task ClosingReleasesWhoeverWaits()
    {
        var f = new SendQueue(); var t = Task.Run(f.Take);
        await Task.Delay(50); f.Finish();
        Assert.Null(await t.WaitAsync(TimeSpan.FromSeconds(5)));
        f.Put(Msg.Key, [1]); Assert.Null(f.Take());
    }

    /// Sends non-stop through a pretend network. Returns the queue at the end, in ms, and how much of the network was used.
    static (double PendingFrames, double Usage, int SizeText) CopyItems(double mbps, double outbound)
    {
        var p = new ChunkPacer(); var flight = new Queue<double>(); double now = 0, free = 0, bits = 0, queue = 0;
        while (now < 20_000)
        {
            while (flight.Count < ChunkPacer.Window)
            {
                double b = p.SizeText * 8; p.Sent(now);
                free = Math.Max(free, now) + b / (mbps * 1000); flight.Enqueue(free + outbound);
                if (now > 10_000) { bits += b; queue = Math.Max(queue, free - now); }
            }
            now = flight.Dequeue(); p.DidArrive(now);
        }
        return (queue, bits / 10_000 / (mbps * 1000), p.SizeText);
    }
    [Fact] public void SlowNetworkUsesSmallChunks() { var (queue, usage, _) = CopyItems(10, 40); Assert.True(queue < 100 && usage > 0.9, $"{queue} {usage}"); }
    [Fact] public void CopyFromOutsideDoesNotDelayTheMouse() { var (queue, usage, _) = CopyItems(50, 13); Assert.True(queue < 60 && usage > 0.9, $"{queue} {usage}"); }
    [Fact] public void HomeNetworkUsesTheLargest() { var (_, usage, t) = CopyItems(900, 2); Assert.Equal(ChunkPacer.Largest, t); Assert.True(usage > 0.9, $"{usage}"); }
    [Fact] public void DistantNetworkIsNotStuckOnSmallChunks() => Assert.Equal(ChunkPacer.Largest, CopyItems(500, 250).SizeText);
}
