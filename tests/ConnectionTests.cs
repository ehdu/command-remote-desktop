using System.Buffers.Binary;
using System.Net;
using System.Net.Security;
using System.Net.Sockets;
using System.Security.Authentication;
using System.Security.Cryptography;
using System.Security.Cryptography.X509Certificates;
using System.Text;
using System.Text.Json;
using CommandRemoteDesktop;

/// A pretend Mac, on this machine, to check the main promise: the password only goes to the known Mac.
[Collection("folder")]
public sealed class ConnectionTests : IDisposable
{
    const string Password = "secret-that-must-not-leak";
    readonly string before = Log.Folder, folder = Path.Combine(Path.GetTempPath(), "crd-test-" + Guid.NewGuid().ToString("N"));
    readonly TcpListener port = new(IPAddress.Loopback, 0);
    readonly X509Certificate2 certificate;
    string Identity => Convert.ToHexString(SHA256.HashData(certificate.RawData));

    public ConnectionTests()
    {
        Log.Folder = Path.Combine(folder, "app");
        using var k = ECDsa.Create(ECCurve.NamedCurves.nistP256);
        using var c = new CertificateRequest("CN=Pretend Mac", k, HashAlgorithmName.SHA256).CreateSelfSigned(DateTimeOffset.Now.AddDays(-1), DateTimeOffset.Now.AddDays(1));
        certificate = X509CertificateLoader.LoadPkcs12(c.Export(X509ContentType.Pfx), null);
        port.Start();
    }
    public void Dispose() { port.Stop(); certificate.Dispose(); Log.Folder = before; if (Directory.Exists(folder)) Directory.Delete(folder, true); }

    Connection Fresh() => new() { OnPort = ((IPEndPoint)port.LocalEndpoint).Port };
    static Task<string> SignIn(Connection c, string identity) => c.SignIn(identity, "127.0.0.1", "me", Password, 25, false);

    /// Everything that arrived, already decrypted, until the other side closes.
    async Task<byte[]> Listen()
    {
        using var t = await port.AcceptTcpClientAsync(); using var s = new SslStream(t.GetStream());
        var m = new MemoryStream();
        try { await s.AuthenticateAsServerAsync(certificate); await s.CopyToAsync(m); }
        catch (Exception e) when (e is IOException or AuthenticationException) { }
        return m.ToArray();
    }
    static async Task<(byte Kind, byte[] D)> Read(Stream s)
    {
        var header = new byte[5]; await s.ReadExactlyAsync(header);
        var d = new byte[BinaryPrimitives.ReadInt32BigEndian(header.AsSpan(1))]; await s.ReadExactlyAsync(d);
        return (header[0], d);
    }
    static async Task SendOut(Stream s, byte kind, byte[] d)
    {
        var p = new byte[5 + d.Length]; p[0] = kind; BinaryPrimitives.WriteInt32BigEndian(p.AsSpan(1), d.Length); d.CopyTo(p, 5);
        await s.WriteAsync(p);
    }

    [Fact]
    public async Task AnotherMacAtTheSameAddressGetsNothing()
    {
        var heard = Listen();
        using (var c = Fresh()) await Assert.ThrowsAsync<Refused>(() => SignIn(c, new string('A', 64)));
        Assert.Empty(await heard.WaitAsync(TimeSpan.FromSeconds(10)));
    }

    [Fact]
    public async Task FirstTimeShowsTheCodeWithoutSendingAnything()
    {
        var heard = Listen();
        using (var c = Fresh()) Assert.Equal(Identity, (await Assert.ThrowsAsync<NewMac>(() => SignIn(c, ""))).Identity);
        Assert.Empty(await heard.WaitAsync(TimeSpan.FromSeconds(10)));
    }

    [Fact]
    public async Task WhoeverDoesNotEncryptDoesNotGetThePassword()
    {
        var heard = Task.Run(async () =>
        {
            using var t = await port.AcceptTcpClientAsync(); var s = t.GetStream(); var m = new MemoryStream(); var b = new byte[4096];
            m.Write(b, 0, await s.ReadAsync(b));
            await s.WriteAsync("I do not speak TLS\r\n"u8.ToArray());
            try { await s.CopyToAsync(m); } catch (IOException) { }
            return m.ToArray();
        });
        using (var c = Fresh()) await Assert.ThrowsAnyAsync<Exception>(() => SignIn(c, Identity));
        Assert.DoesNotContain(Password, Encoding.Latin1.GetString(await heard.WaitAsync(TimeSpan.FromSeconds(10))));
    }

    /// The opposite of the others: without this one, they would pass even if the password never went to anyone. And the file arrives whole, whatever the size of the chunks.
    [Fact]
    public async Task TheKnownMacGetsThePasswordAndTheWholeFile()
    {
        var mac = Task.Run(async () =>
        {
            using var t = await port.AcceptTcpClientAsync(); using var s = new SslStream(t.GetStream());
            await s.AuthenticateAsServerAsync(certificate);
            var (kind, d) = await Read(s); Assert.Equal(Msg.SignIn, kind);
            var password = JsonSerializer.Deserialize<Dictionary<string, string>>(d)!["senha"];
            await SendOut(s, Msg.Reply, [1]);
            var m = new MemoryStream(); var sizes = new HashSet<int>();
            while (true)
            {
                (kind, d) = await Read(s);
                if (kind == Msg.FileData) { m.Write(d, 4, d.Length - 4); sizes.Add(d.Length - 4); await SendOut(s, Msg.FileAckMac, d[..4]); }
                if (kind == Msg.FileEnd) { await SendOut(s, Msg.FileReady, d); return (password, m.ToArray(), sizes.Max()); }
            }
        });
        var payload = RandomNumberGenerator.GetBytes(5_000_003);
        Directory.CreateDirectory(folder); var path = Path.Combine(folder, "a.bin"); File.WriteAllBytes(path, payload);
        using var c = Fresh();
        Assert.Equal("", await SignIn(c, Identity));
        using var a = new FileTransfer(c); var didArrive = new TaskCompletionSource(); a.OnArrivedOnMac += didArrive.SetResult;
        c.Start(); a.Send([path]);
        var (got, bytes, largest) = await mac.WaitAsync(TimeSpan.FromSeconds(30));
        await didArrive.Task.WaitAsync(TimeSpan.FromSeconds(10));
        Assert.Equal(Password, got); Assert.Equal(payload, bytes); Assert.InRange(largest, 16 * 1024 + 1, ChunkPacer.Largest);
    }

    /// Four files on the Mac must be four here, each with its own content.
    [Fact]
    public async Task SimilarNamesAllArrive()
    {
        string[] names = ["nota:1.txt", "nota?1.txt", "Foto.png", "foto.png"];
        var mac = Task.Run(async () =>
        {
            using var t = await port.AcceptTcpClientAsync(); using var s = new SslStream(t.GetStream());
            await s.AuthenticateAsServerAsync(certificate);
            await Read(s); await SendOut(s, Msg.Reply, [1]);
            await SendOut(s, Msg.FileOffer, JsonSerializer.SerializeToUtf8Bytes(new FileList(7, [.. names.Select(n => new FileItem(n, 1, false))])));
            while ((await Read(s)).Kind != Msg.FileRequest) { }
            await SendOut(s, Msg.FileDataMac, [0, 0, 0, 7, .. "1234"u8]);
            await SendOut(s, Msg.FileEndMac, [0, 0, 0, 7]);
            try { while (true) await Read(s); } catch (IOException) { }
        });
        var didArrive = new TaskCompletionSource<List<string>>(TaskCreationOptions.RunContinuationsAsynchronously);
        using (var c = Fresh())
        {
            await SignIn(c, Identity);
            using var a = new FileTransfer(c);
            a.OnOffer += _ => a.Lower(); a.OnArrivedOnWindows += (l, _) => didArrive.TrySetResult(l); a.OnFailure += m => didArrive.TrySetException(new Exception(m));
            c.Start();
            var l = await didArrive.Task.WaitAsync(TimeSpan.FromSeconds(10));
            try { Assert.Equal(["1", "2", "3", "4"], l.Select(File.ReadAllText)); Assert.Equal(4, Directory.GetFiles(Path.GetDirectoryName(l[0])!).Length); }
            finally { Directory.Delete(Path.GetDirectoryName(l[0])!, true); }
        }
        await mac.WaitAsync(TimeSpan.FromSeconds(10));
    }

    /// Cancelling while the folder is still being listed: a start after the cancellation would leave a copy open on the Mac.
    [Fact]
    public async Task CancelNeverLeavesACopyOpenOnTheMac()
    {
        var mac = Task.Run(async () =>
        {
            using var t = await port.AcceptTcpClientAsync(); using var s = new SslStream(t.GetStream());
            await s.AuthenticateAsServerAsync(certificate);
            await Read(s); await SendOut(s, Msg.Reply, [1]);
            bool opened = false; int leftOver = 0;
            while (true)
            {
                var (kind, _) = await Read(s);
                if (kind == Msg.FileStart) opened = true; else if (kind == Msg.FileCancel) opened = false;
                if (kind == Msg.RequestKeyframe && opened) leftOver++; // marks the end of each attempt
                if (kind == Msg.Quit) return leftOver;
            }
        });
        Directory.CreateDirectory(folder); for (int i = 0; i < 1500; i++) File.WriteAllText(Path.Combine(folder, i + ".txt"), "x");
        var c = Fresh(); await SignIn(c, Identity); c.Start();
        using (var a = new FileTransfer(c))
            foreach (int pending in new[] { 0, 0, 5, 10, 20, 40, 80 })
            {
                a.Send([folder]); await Task.Delay(pending); a.CancelCopy();
                for (int i = 0; i < 200 && a.Sending; i++) await Task.Delay(25);
                c.RequestKeyframe();
            }
        c.SayGoodbye(); c.Dispose();
        Assert.Equal(0, await mac.WaitAsync(TimeSpan.FromSeconds(20)));
    }

    /// Closing the window right when the reconnection completes. The window never shows; the path is the real one.
    [Fact]
    public async Task ClosingDuringReconnectionTellsTheMac()
    {
        var mac = Task.Run(async () =>
        {
            using var t = await port.AcceptTcpClientAsync(); using var s = new SslStream(t.GetStream());
            await s.AuthenticateAsServerAsync(certificate);
            await Read(s); await SendOut(s, Msg.Reply, [1]);
            try { while (true) if ((await Read(s)).Kind == Msg.Quit) return true; } catch (IOException) { return false; }
        });
        var ready = new TaskCompletionSource<Connection>(TaskCreationOptions.RunContinuationsAsynchronously);
        var window = new SessionWindow(null, "test", null, new SavedMac { MacSound = false }, () => ready.Task);
        typeof(SessionWindow).GetMethod("Dropped", System.Reflection.BindingFlags.Instance | System.Reflection.BindingFlags.NonPublic)!.Invoke(window, ["drop", false]);
        var c = Fresh(); await SignIn(c, Identity);
        window.Dispose();
        ready.SetResult(c);
        Assert.True(await mac.WaitAsync(TimeSpan.FromSeconds(10)), "the Mac did not get the goodbye");
    }

    /// Closing the window in the middle of a copy: without the goodbye, the Mac thinks the network dropped and stays open for a minute before locking.
    [Fact]
    public async Task ClosingDuringACopyTellsTheMac()
    {
        var began = new TaskCompletionSource(TaskCreationOptions.RunContinuationsAsynchronously);
        var mac = Task.Run(async () =>
        {
            using var t = await port.AcceptTcpClientAsync(); t.ReceiveBufferSize = 64 * 1024; using var s = new SslStream(t.GetStream());
            await s.AuthenticateAsServerAsync(certificate);
            await Read(s); await SendOut(s, Msg.Reply, [1]);
            using var end = new CancellationTokenSource(); using var tries = new SemaphoreSlim(1);
            async Task Respond(byte kind, byte[] d) { await tries.WaitAsync(); try { await SendOut(s, kind, d); } catch (Exception e) when (e is IOException or ObjectDisposedException) { } finally { tries.Release(); } }
            var picture = Task.Run(async () => { while (!end.IsCancellationRequested) { await Respond(Msg.MacSound, new byte[40_000]); await Task.Delay(2); } }); // the screen keeps arriving
            try
            {
                for (int n = 0; ;)
                {
                    var (kind, d) = await Read(s);
                    if (kind == Msg.Quit) return true;
                    if (kind != Msg.FileData) continue;
                    await Task.Delay(30); // slow network: there is always a file on the way
                    _ = Respond(Msg.FileAckMac, d[..4]);
                    if (++n == 20) began.SetResult();
                }
            }
            catch (IOException) { return false; }
            finally { end.Cancel(); await picture; }
        });
        Directory.CreateDirectory(folder); var path = Path.Combine(folder, "a.bin"); File.WriteAllBytes(path, new byte[60_000_000]);
        var c = Fresh(); await SignIn(c, Identity);
        var dropped = false; c.OnDropped += (_, _) => dropped = true;
        using var a = new FileTransfer(c); c.Start(); a.Send([path]);
        await began.Task.WaitAsync(TimeSpan.FromSeconds(20));
        c.SayGoodbye(); c.Dispose();
        Assert.True(await mac.WaitAsync(TimeSpan.FromSeconds(15)), "the Mac did not get the goodbye");
        Assert.False(dropped); // closing on purpose is not a drop
    }
}
