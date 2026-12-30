namespace CommandRemoteDesktop;

/// The "Automatic" quality: gets the network delay once a second and says how many Mbps to ask the Mac for.
/// Goes down fast when the network fills up and up slowly, so the picture does not keep swinging.
sealed class NetworkQuality
{
    public const int Initial = 25;
    static readonly int[] Steps = [2, 3, 6, 12, 25, 50, 80];
    const int PendingFrames = 60;     // ms above normal for this network: data is queueing
    /// Above the initial value, only on the home network (in ms): elsewhere, more than this fills the queue, and picture and sound stutter.
    static int Near(int mbps) => mbps switch { 80 => 3, 50 => 6, _ => int.MaxValue };
    const int StepUp = 10, StepUpAtMost = 120;

    readonly Queue<int> minute = new(), lastOnes = new();
    int step = Array.IndexOf(Steps, Initial), good, pending = StepUp, sinceRise = 1000;

    public int Mbps => Steps[step];

    /// From 0 (no answer) to 4 bars.
    public int Signal { get; private set; } = 4;

    /// `idle`: files are moving, which fills the network by itself; then the delay says nothing about the picture.
    /// Returns true if the step changed.
    public bool Measure(int ms, bool idle = false)
    {
        Put(minute, ms, 60); Put(lastOnes, ms, 5);
        Signal = ms > 3000 ? 0 : lastOnes.Average() switch { < 40 => 4, < 90 => 3, < 200 => 2, _ => 1 };
        if (sinceRise < 1000 && ++sinceRise == 60) pending = StepUp; // the rise held up
        if (idle) { lastOnes.Clear(); good = 0; return false; }

        int normal = minute.Min(), fullOnes = lastOnes.Count(a => a > normal + PendingFrames);
        // One isolated hiccup is common on mobile and does not count; three in five seconds, or a very long one, do.
        if (fullOnes >= 3 || ms > 2500) return StepDown();
        if (lastOnes.Count == 5 && normal / 1.3 > Near(Mbps)) return StepDown(); // left home without disconnecting
        good = fullOnes == 0 ? good + 1 : 0;
        if (good < pending || step == Steps.Length - 1 || normal > Near(Steps[step + 1])) return false;
        step++; good = 0; sinceRise = 0;
        return true;
    }

    bool StepDown()
    {
        // Went up and filled at once: this network cannot take more than that, so wait longer before trying again.
        if (sinceRise < 20) pending = Math.Min(pending * 2, StepUpAtMost);
        sinceRise = 1000; good = 0; lastOnes.Clear();
        if (step == 0) return false;
        step--;
        return true;
    }

    static void Put(Queue<int> q, int v, int max) { q.Enqueue(v); if (q.Count > max) q.Dequeue(); }
}
