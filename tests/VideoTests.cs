using CommandRemoteDesktop;

/// Needs a real graphics card; CI leaves this one out.
[Collection("folder")]
public class VideoTests
{
    [Fact, Trait("needs", "gpu")]
    public void RebuildsTheDeviceInTheSameWindow()
    {
        Exception? failure = null;
        var t = new Thread(() => { try { RunLoopMain(); } catch (Exception e) { failure = e; } });
        t.SetApartmentState(ApartmentState.STA); t.Start();
        Assert.True(t.Join(30_000), "hung");
        if (failure != null) throw new Exception(failure.Message, failure);
    }

    static void RunLoopMain()
    {
        var before = Log.Folder;
        Log.Folder = Path.Combine(Path.GetTempPath(), "crd-test-video");
        try
        {
            using var j = new Form { ClientSize = new Size(320, 200), ShowInTaskbar = false };
            int losses = 0; string? failureText = null;
            var v = new Video(j.Handle, 320, 200) { OnLost = () => Interlocked.Increment(ref losses), OnFailure = m => failureText = m };
            for (int tries = 1; tries <= 3; tries++)
            {
                WaitFor(() => v.Setups == tries || failureText != null);
                Assert.Null(failureText); Assert.Equal(tries, v.Setups); Assert.Equal(tries - 1, Volatile.Read(ref losses));
                if (tries == 3) break;
                v.SimulateLoss();
                WaitFor(() => Volatile.Read(ref losses) == tries || failureText != null);
            }
            v.Dispose();
        }
        finally { Log.Folder = before; }
    }
    static void WaitFor(Func<bool> isReady) { for (long until = Environment.TickCount64 + 8000; !isReady() && Environment.TickCount64 < until;) { Application.DoEvents(); Thread.Sleep(10); } }
}
