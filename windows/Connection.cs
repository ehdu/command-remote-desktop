using System.Buffers.Binary;
using System.Collections.Concurrent;
using System.Net;
using System.Net.NetworkInformation;
using System.Net.Security;
using System.Net.Sockets;
using System.Security.Authentication;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;

namespace CommandRemoteDesktop;

/// Messages: [type: 1 byte][size: 4 bytes, big-endian][content]
static class Msg
{
    public const byte SignIn = 1, MoveTo = 2, MouseButton = 3, Wheel = 4, Key = 5, TextColor = 6, RequestKeyframe = 7, Ping = 8, Received = 9;
    public const byte FileStart = 10, FileData = 11, FileEnd = 12, FileAck = 13, FileRequest = 14, FileCancel = 15, Quality = 16, Letter = 17, Quit = 18, Pause = 19, CopyPending = 20;
    public const byte Reply = 129, Screen = 130, Frame = 131, MacText = 132, Pong = 133, Cursor = 134, MacSound = 135, Backdrop = 146, PasteMenu = 147, Version = 148;
    public const byte FileOffer = 140, FileDataMac = 141, FileEndMac = 142, FileAckMac = 143, FileReady = 144, FileError = 145;
}

/// Version of the conversation between the two sides. Whoever does not send one predates it: counts as 1.
/// A new message the other side can ignore changes nothing here; a format change raises `Current`; `Minimum` only goes up when the old version can no longer be served.
static class ProtocolVersion
{
    public const int Current = 2, Minimum = 1;
    public static readonly string Version = typeof(ProtocolVersion).Assembly.GetName().Version?.ToString(3) ?? "";

    /// What the Mac said about itself: {"protocolo":"2","versao":"0.1.0"}.
    public static (int Number, string Version) Read(byte[] d)
    {
        try
        {
            var j = JsonSerializer.Deserialize<Dictionary<string, string>>(d);
            return (int.TryParse(j?.GetValueOrDefault("protocolo"), out var n) ? n : 1, j?.GetValueOrDefault("versao") ?? "");
        }
        catch (JsonException) { return (1, ""); }
    }
}

/// The Mac answered and did not accept: no use trying again.
sealed class Refused(string reason) : Exception(reason);

/// First time at this address: the person still has to check the code. Nothing was sent.
sealed class NewMac(string identity) : Exception { public string Identity => identity; }

sealed class Connection : IDisposable
{
    public const int Port = 25250;
    readonly TcpClient tcp = new() { NoDelay = true };
    readonly SendQueue output = new();
    /// Only the tests change the port.
    public int OnPort { get; init; } = Port;
    Stream network = null!;
    int closed;
    long lastSignal = Environment.TickCount64;
    /// Comes right after the sign-in, before the first screen. An old Mac does not send it.
    public int MacProtocol { get; private set; } = 1;

    public event Action<int, int>? OnScreenChanged;
    public event Action<byte[]>? OnFrame;
    public event Action<string>? OnText;
    public event Action<byte[]>? OnBackdrop;
    public event Action<byte[]>? OnSound;
    public event Action? OnPasteFromMenu;
    public event Action<byte, byte[]>? OnFileMessage;
    public event Action<int, int, byte[]>? OnCursorChanged;
    /// Reason, and whether the Mac ended it on purpose.
    public event Action<string, bool>? OnDropped;

    /// Connects, checks that it is the right Mac and only then signs in. Returns a notice from the Mac, or empty. Throws with the reason if refused.
    /// `identity` = the stored fingerprint of this Mac; empty the first time, and then it stops before the password with NewMac.
    public async Task<string> SignIn(string identity, string address, string user, string password, int maxMbps, bool sound, string screen = "", bool lockOnExit = false, bool blackOut = false, bool copyItems = true, int grace = 60)
    {
        using var limit = new CancellationTokenSource(TimeSpan.FromSeconds(12));
        IPAddress? ip = null; string got = "";
        try
        {
            ip = IPAddress.TryParse(address, out var direct) ? direct
                : (await Dns.GetHostAddressesAsync(address, limit.Token)).OrderBy(a => a.AddressFamily == AddressFamily.InterNetwork ? 0 : 1).First();
            await tcp.ConnectAsync(ip, OnPort, limit.Token);
            var tls = new SslStream(tcp.GetStream());
            network = tls;
            // There is no authority to sign it: what counts is the fingerprint the person checked, whole, and nothing else.
            await tls.AuthenticateAsClientAsync(new SslClientAuthenticationOptions
            {
                TargetHost = "command-remote-desktop", EnabledSslProtocols = SslProtocols.Tls12 | SslProtocols.Tls13, AllowTlsResume = false, AllowRenegotiation = false,
                RemoteCertificateValidationCallback = (_, c, _, _) => { got = c == null ? "" : Convert.ToHexString(SHA256.HashData(c.GetRawCertData())); return got != "" && (identity == "" || got == identity); },
            }, limit.Token);
            if (identity == "") throw new NewMac(got);
            var login = JsonSerializer.SerializeToUtf8Bytes(new Dictionary<string, string> { ["usuario"] = user, ["senha"] = password, ["maxMbps"] = (maxMbps > 0 ? maxMbps : NetworkQuality.Initial).ToString(), ["som"] = sound ? "1" : "0", ["tela"] = screen, ["idioma"] = Language.Current, ["bloquear"] = lockOnExit ? "1" : "0", ["tolerancia"] = grace.ToString(), ["apagar"] = blackOut ? "1" : "0", ["copiar"] = copyItems ? "1" : "0", ["protocolo"] = ProtocolVersion.Current.ToString(), ["versao"] = ProtocolVersion.Version });
            await network.WriteAsync(Packet(Msg.SignIn, login), limit.Token);
            var header = new byte[5];
            await network.ReadExactlyAsync(header, limit.Token);
            int n = BinaryPrimitives.ReadInt32BigEndian(header.AsSpan(1));
            if (header[0] != Msg.Reply || n < 1 || n > 4096) throw new Exception(T("Unexpected answer from the Mac."));
            var d = new byte[n];
            await network.ReadExactlyAsync(d, limit.Token);
            var text = Encoding.UTF8.GetString(d, 1, n - 1);
            if (d[0] != 1) throw new Refused(text);
            return text;
        }
        catch (AuthenticationException) when (got != "" && identity != "" && got != identity)
        {
            Log.Write("different identity: password not sent");
            throw new Refused(T("Whatever answered at this address is not the Mac you know. Your password was not sent. If you reinstalled the Mac, remove this computer under General and connect again."));
        }
        catch (AuthenticationException) { throw new Exception(T("Whatever answered has no secure connection. Your password was not sent.")); }
        catch (Exception e) when (e is OperationCanceledException or SocketException && ip != null && IsTailscale(ip) && !TailscaleIsOn()) { throw new Exception(T("Tailscale is off on this computer. Turn it on and try again.")); }
        catch (OperationCanceledException) { throw new Exception(T("The Mac did not answer. Check that it is on, on the same network or on Tailscale, with Command Remote Desktop open.")); }
        catch (SocketException) { throw new Exception(T("Could not connect. Check that the Mac is on the same network or on Tailscale, with Command Remote Desktop open.")); }
        catch (IOException) { throw new Exception(T("The Mac closed the connection.")); }
    }

    static bool IsTailscale(IPAddress ip)
    {
        var b = ip.GetAddressBytes();
        return b.Length == 4 && b[0] == 100 && (b[1] & 0xC0) == 64;
    }
    /// Only to explain a failure better: what protects the password is the Mac's identity.
    static bool TailscaleIsOn()
    {
        try { return NetworkInterface.GetAllNetworkInterfaces().Any(i => i.OperationalStatus == OperationalStatus.Up && i.GetIPProperties().UnicastAddresses.Any(a => IsTailscale(a.Address))); }
        catch (NetworkInformationException) { return true; }
    }

    public void Start()
    {
        Interlocked.Exchange(ref lastSignal, Environment.TickCount64);
        (reader = new Thread(Read) { IsBackground = true, Name = "net-read" }).Start();
        new Thread(Write) { IsBackground = true, Name = "net-write" }.Start();
        new Thread(PingLoop) { IsBackground = true, Name = "net-ping" }.Start();
    }

    void Read()
    {
        try
        {
            var header = new byte[5];
            while (true)
            {
                network.ReadExactly(header);
                int n = BinaryPrimitives.ReadInt32BigEndian(header.AsSpan(1));
                if (n < 0 || n > 64_000_000) throw new IOException("Invalid message");
                var d = new byte[n];
                network.ReadExactly(d);
                Interlocked.Exchange(ref lastSignal, Environment.TickCount64);
                if (leaving) continue; // only waiting for the Mac to close
                switch (header[0])
                {
                    case Msg.Version:
                        (MacProtocol, var version) = ProtocolVersion.Read(d);
                        Log.Write($"mac: version {version} protocol {MacProtocol}");
                        break;
                    case Msg.Screen when MacProtocol < ProtocolVersion.Minimum: Drop(T("The app on the Mac is too old for this computer. Update it."), true); return;
                    case Msg.Screen when n == 8:
                        OnScreenChanged?.Invoke(BinaryPrimitives.ReadInt32BigEndian(d), BinaryPrimitives.ReadInt32BigEndian(d.AsSpan(4)));
                        break;
                    case Msg.Frame when n > 1: OnFrame?.Invoke(d); break;
                    case Msg.MacText: OnText?.Invoke(Encoding.UTF8.GetString(d)); break;
                    case Msg.Pong when n == 8: MeasureDelay(BinaryPrimitives.ReadInt64BigEndian(d)); break;
                    case Msg.Backdrop: OnBackdrop?.Invoke(d); break;
                    case Msg.MacSound: OnSound?.Invoke(d); break;
                    case Msg.PasteMenu: OnPasteFromMenu?.Invoke(); break;
                    case >= Msg.FileOffer and <= Msg.FileError: OnFileMessage?.Invoke(header[0], d); break;
                    case Msg.Cursor when n > 4: OnCursorChanged?.Invoke(BinaryPrimitives.ReadUInt16BigEndian(d), BinaryPrimitives.ReadUInt16BigEndian(d.AsSpan(2)), d[4..]); break;
                    case Msg.Reply when n > 0 && d[0] == 0: Drop(Encoding.UTF8.GetString(d, 1, n - 1), true); return; // no text: the Mac is restarting, close without a message
                }
            }
        }
        catch (Exception) { Drop(T("The connection to the Mac was lost.")); }
    }

    int pings, delaySum, worstDelay;
    int lastDelay = -1;
    readonly ConcurrentQueue<long> unanswered = new();
    /// Once a second: round trip to the Mac in ms, or how long the answer has been awaited, if it has not come.
    public event Action<int>? OnMeasured;
    static int ElapsedSince(long moment) => (int)System.Diagnostics.Stopwatch.GetElapsedTime(moment).TotalMilliseconds;
    void MeasureDelay(long sentAt)
    {
        int ms = ElapsedSince(sentAt);
        unanswered.TryDequeue(out _);
        Volatile.Write(ref lastDelay, ms);
        delaySum += ms; worstDelay = Math.Max(worstDelay, ms);
        if (++pings < 10) return;
        Log.Write($"network: average={delaySum / pings}ms worst={worstDelay}ms");
        pings = delaySum = worstDelay = 0;
    }

    void Write()
    {
        try { while (output.Take() is { } p) network.Write(p); }
        catch (Exception) { Drop(T("The connection to the Mac was lost.")); }
    }

    void PingLoop()
    {
        while (closed == 0)
        {
            int measure = unanswered.TryPeek(out var oldest) ? ElapsedSince(oldest) : Volatile.Read(ref lastDelay);
            if (measure >= 0) OnMeasured?.Invoke(measure);
            var d = new byte[8];
            var now = System.Diagnostics.Stopwatch.GetTimestamp(); // the ordinary clock moves in steps of 16 ms
            BinaryPrimitives.WriteInt64BigEndian(d, now);
            unanswered.Enqueue(now);
            Send(Msg.Ping, d);
            // Changed Wi-Fi or lost signal: Windows would take minutes to notice by itself.
            if (Environment.TickCount64 - Interlocked.Read(ref lastSignal) > 6000) { Drop(T("The Mac stopped responding.")); return; }
            Thread.Sleep(1000);
        }
    }

    void Drop(string reason, bool permanent = false)
    {
        if (Interlocked.Exchange(ref closed, 1) != 0) return;
        tcp.Close();
        output.Finish();
        if (leaving) return; // it was the Mac that closed, because we asked
        Log.Write("dropped: " + reason);
        OnDropped?.Invoke(reason, permanent);
    }

    static byte[] Packet(byte kind, ReadOnlySpan<byte> d)
    {
        var p = new byte[d.Length + 5];
        p[0] = kind;
        BinaryPrimitives.WriteInt32BigEndian(p.AsSpan(1), d.Length);
        d.CopyTo(p.AsSpan(5));
        return p;
    }

    public void Send(byte kind, ReadOnlySpan<byte> d)
    {
        if (closed != 0) return;
        output.Put(kind, Packet(kind, d));
    }

    static void P(Span<byte> d, int i, ushort v) => BinaryPrimitives.WriteUInt16BigEndian(d[i..], v);

    public void MoveTo(ushort x, ushort y) { Span<byte> d = stackalloc byte[4]; P(d, 0, x); P(d, 2, y); Send(Msg.MoveTo, d); }
    public void MouseButton(byte b, bool pressed, ushort x, ushort y)
    {
        Span<byte> d = stackalloc byte[6];
        d[0] = b; d[1] = (byte)(pressed ? 1 : 0); P(d, 2, x); P(d, 4, y);
        Send(Msg.MouseButton, d);
    }
    public void Wheel(short dx, short dy) { Span<byte> d = stackalloc byte[4]; P(d, 0, (ushort)dx); P(d, 2, (ushort)dy); Send(Msg.Wheel, d); }
    /// The letter the Windows keyboard produced; the Mac finds out which of its keys types the same.
    public void Letter(ushort code, string text)
    {
        Span<byte> d = stackalloc byte[2 + text.Length * 2];
        P(d, 0, code);
        for (int i = 0; i < text.Length; i++) P(d, 2 + i * 2, text[i]);
        Send(Msg.Letter, d);
    }
    public void Key(ushort code, bool pressed) { Span<byte> d = stackalloc byte[3]; P(d, 0, code); d[2] = (byte)(pressed ? 1 : 0); Send(Msg.Key, d); }
    public void TextColor(string t) => Send(Msg.TextColor, Encoding.UTF8.GetBytes(t));
    public void Quality(int mbps) { Span<byte> d = stackalloc byte[2]; P(d, 0, (ushort)mbps); Send(Msg.Quality, d); }
    /// Window minimized: the Mac stops sending pictures. An old Mac ignores this.
    public void Pause(bool yes) => Send(Msg.Pause, [(byte)(yes ? 1 : 0)]);
    /// There is a large copy here that only goes when pasted. An old Mac ignores this.
    public void NotifyPendingCopy() => Send(Msg.CopyPending, default);
    /// The copy will not go any more: the Mac releases the click it held on the menu's "Paste".
    public void ReleaseMenu() => Send(Msg.FileCancel, default);
    public void RequestKeyframe() => Send(Msg.RequestKeyframe, default);
    public void Received() => Send(Msg.Received, default);

    Thread? reader;
    volatile bool leaving;

    /// Closed on purpose: tells the Mac, which locks at once instead of waiting for a reconnection.
    public void SayGoodbye()
    {
        if (closed != 0) return;
        leaving = true;
        Send(Msg.Quit, default);
        output.Finish(dropFiles: true);
        // Waits for the Mac to close, without ceasing to read: closing here while pictures still arrive makes Windows throw away what has not left, and the goodbye would go with it.
        if (reader?.Join(5000) == false) Log.Write("goodbye without an answer from the Mac");
    }

    /// Signed in, but the window closed meanwhile. Just closing would look like a drop, and the Mac would stay open waiting for the person.
    public void Abandon() { Start(); SayGoodbye(); Dispose(); }

    public void Dispose()
    {
        if (Interlocked.Exchange(ref closed, 1) != 0) return;
        tcp.Close();
        output.Finish();
    }
}
