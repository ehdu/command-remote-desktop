using System.Buffers.Binary;
using NAudio.CoreAudioApi;
using NAudio.Wave;

namespace CommandRemoteDesktop;

/// Plays the Mac's sound. Packet: [rate: 4 bytes][channels: 1 byte][PCM 16 bits].
sealed class MacSound : IDisposable
{
    WasapiOut? output;
    BufferedWaveProvider? queue;
    int rate, channels;
    long tryLater;
    readonly SoundReserve reserve = new();

    public void PlayPacket(byte[] d)
    {
        if (d.Length < 7 || Environment.TickCount64 < tryLater) return;
        try
        {
            int t = BinaryPrimitives.ReadInt32BigEndian(d), c = d[4];
            if (output == null || t != rate || c != channels || output.PlaybackState == PlaybackState.Stopped) Open(t, c);
            int perMs = rate * channels * 2 / 1000;
            var (silence, trim) = reserve.DidArrive(queue!.BufferedBytes / perMs, Environment.TickCount64);
            Note(silence, trim);
            if (trim > 0) queue.Read(new byte[trim * perMs], 0, trim * perMs);
            if (silence > 0) queue.AddSamples(new byte[silence * perMs], 0, silence * perMs);
            queue.AddSamples(d, 5, d.Length - 5);
        }
        catch (Exception e) { Log.Write("sound: " + e.Message); Finish(); tryLater = Environment.TickCount64 + 5000; }
    }

    // Summary every 5 s, to know whether the sound failed for lack or for excess.
    long sumSince, sumLast;
    int sumPackets, sumGaps, sumGap, sumTrimmed;
    void Note(int silence, int trim)
    {
        long now = Environment.TickCount64, gap = now - sumLast;
        sumLast = now;
        if (gap < 600) { sumGap = Math.Max(sumGap, (int)gap); if (silence > 0) sumGaps++; }
        sumPackets++; sumTrimmed += trim;
        if (now - sumSince < 5000) return;
        if (sumPackets > 30) Log.Write($"sound 5s: packets={sumPackets} gaps={sumGaps} longestWait={sumGap}ms trimmed={sumTrimmed}ms reserve={reserve.Target}ms");
        sumSince = now; sumPackets = sumGaps = sumGap = sumTrimmed = 0;
    }

    void Open(int t, int c)
    {
        if (t is < 8000 or > 192000 || c is < 1 or > 2) throw new InvalidDataException("unexpected sound format");
        Finish();
        rate = t; channels = c;
        queue = new BufferedWaveProvider(new WaveFormat(t, 16, c)) { BufferDuration = TimeSpan.FromSeconds(1), DiscardOnBufferOverflow = true };
        output = new WasapiOut(AudioClientShareMode.Shared, true, 40);
        output.Init(queue);
        output.Play();
        Log.Write($"sound: {t} Hz, {c} channels");
    }

    void Finish() { try { output?.Dispose(); } catch (Exception) { } output = null; }
    public void Dispose() => Finish();
}

/// How much sound to keep before playing. Too little breaks up when the network lags; too much leaves the sound behind the picture.
sealed class SoundReserve
{
    const int LowestStep = 60, Highest = 200;
    int target = 80, smallest = int.MaxValue;
    long lastItem = -10_000, window, calmSince;
    public int Target => target;

    /// `buffered` = ms left to play when a packet arrives. Returns how many ms of silence to put before it and how many to trim from what is stored.
    public (int Silence, int Trim) DidArrive(int buffered, long now)
    {
        bool wasPlaying = now - lastItem < 600; // the Mac does not send silence: a longer pause is just absence of sound
        if (calmSince == 0) calmSince = now;
        lastItem = now;
        if (buffered == 0)
        {
            if (wasPlaying) { target = Math.Min(target * 8 / 5, Highest); calmSince = now; } // the sound ran out
            Restart(now);
            return (target, 0);
        }
        if (!wasPlaying) Restart(now);
        if (now - calmSince > 60_000) { target = Math.Max(target - 20, LowestStep); calmSince = now; }
        smallest = Math.Min(smallest, buffered);
        if (buffered > target + 400) { Restart(now); return (0, buffered - target); } // froze and then everything came at once
        if (now - window < 8_000) return (0, 0);
        // In 8 s it never got close to using this: it is just delay.
        int surplus = smallest - target;
        Restart(now);
        return (0, surplus > 40 ? surplus : 0);
    }
    void Restart(long now) { smallest = int.MaxValue; window = now; }
}
