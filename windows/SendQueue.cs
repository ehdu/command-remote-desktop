namespace CommandRemoteDesktop;

/// What waits to leave through the network. Mouse, keyboard and confirmations go ahead of files; the rest leaves in the order it came in.
/// Only files are overtaken: a Ctrl+V that got ahead of the text copied before it would paste the old copy.
sealed class SendQueue
{
    readonly LinkedList<(byte Kind, byte[] Packet)> items = new();
    readonly object guardLock = new();
    bool closed;

    static bool ConfigPath(byte kind) => kind is Msg.FileStart or Msg.FileData or Msg.FileEnd;
    static bool Urgent(byte kind) => kind is Msg.MoveTo or Msg.MouseButton or Msg.Wheel or Msg.Key or Msg.Letter or Msg.Ping or Msg.Received or Msg.RequestKeyframe or Msg.Quality or Msg.Pause;

    public void Put(byte kind, byte[] packet)
    {
        lock (guardLock)
        {
            if (closed) return;
            var before = items.Last;
            if (Urgent(kind)) while (before != null && ConfigPath(before.Value.Kind)) before = before.Previous;
            if (before == null) items.AddFirst((kind, packet)); else items.AddAfter(before, (kind, packet));
            Monitor.Pulse(guardLock);
        }
    }

    /// Waits until there is something to send. null = finished, and everything that was left has gone.
    public byte[]? Take()
    {
        lock (guardLock)
        {
            while (items.First == null) { if (closed) return null; Monitor.Wait(guardLock); }
            var p = items.First.Value.Packet;
            items.RemoveFirst();
            return p;
        }
    }

    /// `dropFiles`: the session ended on purpose; the goodbye does not wait for a copy nobody will use.
    public void Finish(bool dropFiles = false)
    {
        lock (guardLock)
        {
            closed = true;
            if (dropFiles) for (var i = items.First; i != null;) { var nextOne = i.Next; if (ConfigPath(i.Value.Kind)) items.Remove(i); i = nextOne; }
            Monitor.PulseAll(guardLock);
        }
    }
}

/// Size of each file chunk. There are always up to `Window` of them on the way: on a slow network, large chunks would queue ahead of the mouse.
/// Grows until the network starts to queue and shrinks when the queue goes past that. The fastest round trip of each round is what counts: jitter delays some, a queue delays all.
/// Same maths as in mac/SendQueue.swift.
sealed class ChunkPacer
{
    public const int Window = 8, Smallest = 8 * 1024, Largest = 128 * 1024;
    const double IsBlank = 12, Mild = 30, Severe = 60; // ms above normal
    readonly Lock guardLock = new();
    readonly Queue<double> outputs = new();
    double normal = double.MaxValue, best = double.MaxValue;
    int rounds;
    public int SizeText { get; private set; } = 16 * 1024;

    public void Sent(double ms) { lock (guardLock) outputs.Enqueue(ms); }
    public void DidArrive(double ms)
    {
        lock (guardLock)
        {
            if (!outputs.TryDequeue(out var left)) return;
            normal = Math.Min(normal, ms - left);
            best = Math.Min(best, ms - left);
            if (++rounds < Window) return; // one decision per window: before that, what comes back is still from the previous size
            double queue = best - normal;
            best = double.MaxValue; rounds = 0;
            if (queue < IsBlank) SizeText = Math.Min(Largest, SizeText * 3 / 2);
            else if (queue < Mild) SizeText = Math.Min(Largest, SizeText * 11 / 10);
            else if (queue > Severe) SizeText = Math.Max(Smallest, SizeText * 6 / 10);
        }
    }
}
