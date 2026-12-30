using System.Buffers.Binary;
using System.Text;
using System.Text.Json;
using System.Text.Json.Serialization;

namespace CommandRemoteDesktop;

/// The JSON names travel over the network and must never change.
sealed record FileItem([property: JsonPropertyName("nome")] string name, [property: JsonPropertyName("tam")] long size, [property: JsonPropertyName("pasta")] bool folder);
/// picture: a PNG that was copied as a picture, not as a file. An old version ignores the mark and gets the file.
/// continues: this Mac finishes sending a copy even if something else is copied meanwhile.
sealed record FileList(uint id, [property: JsonPropertyName("itens")] List<FileItem> items, [property: JsonPropertyName("imagem")] bool picture = false, [property: JsonPropertyName("segue")] bool continues = false)
{
    public long Total => items.Aggregate(0L, (s, i) => i.size > long.MaxValue - s ? long.MaxValue : s + i.size); // Sum would throw on an absurd size
}

/// Copies files both ways. The events can come from any thread.
sealed class FileTransfer : IDisposable
{
    public static readonly string Root = Path.Combine(Path.GetTempPath(), "CommandRemoteDesktop");
    readonly Connection con;
    readonly SemaphoreSlim window = new(ChunkPacer.Window);
    volatile ChunkPacer? pacer; // of the copy being sent
    CancellationTokenSource? sending;
    uint next = 1;

    FileList? offered;
    string folder = "";
    string[] names = []; // where each offered item goes inside the folder
    int index;
    long missing, receivedBytes;
    FileStream? openFile;
    bool downloading;
    readonly Lock guardLock = new();

    public event Action<FileList>? OnOffer;
    public event Action<string, long, long>? OnProgress;   // text, done, total
    public event Action? OnArrivedOnMac;
    public event Action<List<string>, bool>? OnArrivedOnWindows;
    public event Action<string>? OnFailure;

    public FileTransfer(Connection con)
    {
        this.con = con;
        con.OnFileMessage += HandleMessage;
    }

    /// Deletes the copies that were already pasted. The one still on the clipboard stays for up to a day. Call on the window's thread.
    public static void Cleanup()
    {
        try
        {
            if (!Directory.Exists(Root) || !Directory.GetDirectories(Root).Any(d => Directory.GetCreationTime(d) < DateTime.Now.AddHours(-1))) return;
            Cleanup(Root, Clipboard.ContainsFileDropList() ? [.. Clipboard.GetFileDropList().Cast<string>()] : [], DateTime.Now);
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException or System.Runtime.InteropServices.ExternalException) { } // copy in use by another program: left for the next time
    }
    public static void Cleanup(string root, string[] copiedOnes, DateTime now)
    {
        foreach (var d in Directory.GetDirectories(root))
        {
            bool inUse = copiedOnes.Any(c => c.StartsWith(d + Path.DirectorySeparatorChar, StringComparison.OrdinalIgnoreCase));
            if (now - Directory.GetCreationTime(d) <= (inUse ? TimeSpan.FromDays(1) : TimeSpan.FromHours(1))) continue;
            try { Directory.Delete(d, true); } catch (Exception e) when (e is IOException or UnauthorizedAccessException) { }
        }
    }

    static double NowMs => System.Diagnostics.Stopwatch.GetTimestamp() * 1000.0 / System.Diagnostics.Stopwatch.Frequency;
    static byte[] Id(uint v) { var d = new byte[4]; BinaryPrimitives.WriteUInt32BigEndian(d, v); return d; }

    void HandleMessage(byte kind, byte[] d)
    {
        uint id = d.Length >= 4 ? BinaryPrimitives.ReadUInt32BigEndian(d) : 0;
        lock (guardLock)
        {
            try
            {
                switch (kind)
                {
                    case Msg.FileOffer:
                        FinishDownload();
                        var before = stream;
                        offered = JsonSerializer.Deserialize<FileList>(d);
                        if (offered is { continues: false } && before is { Moving: true }) before.Break(); // it would mix the files of the two
                        if (offered != null) OnOffer?.Invoke(offered);
                        break;
                    case Msg.FileDataMac when id == stream?.Files.id && stream.DidArrive(d): OnProgress?.Invoke("", 0, 0); break;
                    case Msg.FileDataMac when downloading && id == offered?.id: Save(d.AsSpan(4)); con.Send(Msg.FileAck, Id(id)); break;
                    case Msg.FileEndMac when downloading && id == offered?.id:
                        if (index < offered.items.Count) throw new IOException(T("the copy arrived incomplete"));
                        downloading = false;
                        OnArrivedOnWindows?.Invoke(offered.items.Zip(names).Where(p => !p.First.name.Contains('/')).Select(p => TargetPath(p.Second)).ToList(), offered.picture);
                        break;
                    case Msg.FileAckMac: if (id == lastId) pacer?.DidArrive(NowMs); try { window.Release(); } catch (SemaphoreFullException) { } break;
                    case Msg.FileReady when id == lastId: lastId = 0; Interlocked.Exchange(ref waitUntil, 0); OnArrivedOnMac?.Invoke(); break;
                    case Msg.FileError when stream?.Cleaned() == true: break;
                    case Msg.FileError: stream?.Break(); Interlocked.Exchange(ref waitUntil, 0); sending?.Cancel(); FinishDownload(); OnFailure?.Invoke(Encoding.UTF8.GetString(d)); break;
                }
            }
            catch (Exception e) when (e is IOException or UnauthorizedAccessException or JsonException or ArgumentException or NotSupportedException)
            {
                FinishDownload();
                con.Send(Msg.FileCancel, default);
                OnFailure?.Invoke(T("Copy failed:") + " " + e.Message);
            }
        }
    }

    // ---- Mac -> Windows

    MacStream? stream; // the copy being pasted, or the last one that was
    public bool Pasting => stream is { Moving: true };

    /// Puts the offered files on the Windows clipboard; they only come when someone pastes. Returns the copy's number, or 0.
    public uint Promise()
    {
        FileList l; lock (guardLock) { if (offered == null) return 0; l = offered; }
        var f = new MacStream(l, id => con.Send(Msg.FileRequest, Id(id)), id => con.Send(Msg.FileAck, Id(id)), () => con.Send(Msg.FileCancel, default));
        return MacCopy.Place(new MacCopy(f, Begin));
    }
    /// The Mac sends one copy at a time.
    bool Begin(MacStream f)
    {
        lock (guardLock)
        {
            if (finished) return false;
            if (f == stream) return true;
            if (downloading || Pasting) { OnFailure?.Invoke(T("Wait for the current copy to finish, then paste again.")); return false; }
            stream?.Break(); stream = f;
            return true;
        }
    }
    bool finished;

    /// Brings the files offered by the Mac into a temporary folder.
    public void Lower()
    {
        lock (guardLock)
        {
            if (offered == null || downloading) return;
            try
            {
                names = Names(offered.items);
                folder = Path.Combine(Root, Guid.NewGuid().ToString("N"));
                Directory.CreateDirectory(folder);
                index = -1; missing = 0; receivedBytes = 0; downloading = true;
                Advance();
                con.Send(Msg.FileRequest, Id(offered.id));
            }
            catch (Exception e) when (e is IOException or UnauthorizedAccessException or ArgumentException) { FinishDownload(); OnFailure?.Invoke(T("Copy failed:") + " " + e.Message); }
        }
    }

    static readonly char[] failedChecks = Path.GetInvalidFileNameChars();
    static readonly HashSet<string> reserved = new(StringComparer.OrdinalIgnoreCase) { "CON", "PRN", "AUX", "NUL", "COM1", "COM2", "COM3", "COM4", "COM5", "COM6", "COM7", "COM8", "COM9", "LPT1", "LPT2", "LPT3", "LPT4", "LPT5", "LPT6", "LPT7", "LPT8", "LPT9" };

    /// Name already cleaned -> full path, always inside the temporary folder.
    string TargetPath(string name)
    {
        var c = Path.GetFullPath(Path.Combine(folder, name));
        if (!c.StartsWith(folder + Path.DirectorySeparatorChar)) throw new IOException(T("invalid file name"));
        return c;
    }
    public static string[] CleanName(string name) => name.Split('/').Select(p =>
        {
            var s = string.Concat(p.Select(c => failedChecks.Contains(c) ? '_' : c)).TrimEnd('.', ' ');
            if (s == "") s = "_";
            return reserved.Contains(s.Split('.')[0]) ? "_" + s : s;
        }).ToArray();

    /// Different names on the Mac can become the same here ("a:1" and "a?1", "Photo" and "photo"): the second gets " (2)" instead of erasing the first.
    /// One path per item, in the same order. What is inside a renamed folder goes along with it.
    public static string[] Names(IReadOnlyList<FileItem> items)
    {
        var usedNames = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        var factor = new Dictionary<string, int>(StringComparer.OrdinalIgnoreCase);
        var folders = new Dictionary<string, string>(); // folder on the Mac -> folder here
        var deduced = new HashSet<string>();         // folders not in the list yet, only an item inside them
        string Free(string inside, string name, bool folder)
        {
            var c = Path.Combine(inside, name);
            if (usedNames.Add(c)) return c;
            var end = folder ? "" : Path.GetExtension(name);
            if (end.Length == name.Length) end = ""; // ".gitignore" is not just an extension
            int n = factor.GetValueOrDefault(c, 1);
            string created;
            do created = Path.Combine(inside, $"{name[..^end.Length]} ({++n}){end}"); while (!usedNames.Add(created));
            factor[c] = n;
            return created;
        }
        var output = new string[items.Count];
        for (int i = 0; i < output.Length; i++)
        {
            var parts = items[i].name.Split('/'); var cleaned = CleanName(items[i].name);
            string mac = "", here = "";
            for (int p = 0; p < parts.Length - 1; p++)
            {
                mac += parts[p] + "/";
                if (!folders.TryGetValue(mac, out var already)) { folders[mac] = already = Free(here, cleaned[p], true); deduced.Add(mac); }
                here = already;
            }
            mac += parts[^1] + "/";
            output[i] = items[i].folder && deduced.Remove(mac) ? folders[mac] : Free(here, cleaned[^1], items[i].folder);
            if (items[i].folder) folders[mac] = output[i];
        }
        return output;
    }

    void Advance()
    {
        while (missing == 0)
        {
            openFile?.Dispose(); openFile = null;
            if (++index >= offered!.items.Count) return;
            var i = offered.items[index];
            var c = TargetPath(names[index]);
            if (i.folder) { Directory.CreateDirectory(c); continue; }
            Directory.CreateDirectory(Path.GetDirectoryName(c)!);
            openFile = File.Create(c);
            missing = i.size;
        }
    }

    void Save(ReadOnlySpan<byte> d)
    {
        while (d.Length > 0)
        {
            if (openFile == null || missing <= 0) throw new IOException(T("too much data"));
            int n = (int)Math.Min(d.Length, missing);
            openFile.Write(d[..n]);
            d = d[n..]; missing -= n; receivedBytes += n;
            if (missing == 0) Advance();
        }
        OnProgress?.Invoke(T("Copying from the Mac"), receivedBytes, offered!.Total);
    }

    void FinishDownload() { downloading = false; openFile?.Dispose(); openFile = null; }

    // ---- Windows -> Mac

    /// Holds until the Mac confirms it saved everything (or we give up waiting).
    public bool Sending => sending != null || Environment.TickCount64 < Interlocked.Read(ref waitUntil);
    long waitUntil;
    uint lastId; // only the confirmation of the most recent copy counts

    /// Adds up the sizes, folders included, and stops as soon as it passes the limit.
    public static long SizeText(IEnumerable<string> paths, long limit)
    {
        long total = 0; int n = 0;
        void AddSizes(string c)
        {
            if (total > limit) return;
            if (++n > 2000) { total = limit + 1; return; }
            var at = File.GetAttributes(c);
            if (!at.HasFlag(FileAttributes.Directory)) { total += new FileInfo(c).Length; return; }
            if (at.HasFlag(FileAttributes.ReparsePoint)) return;
            foreach (var f in Directory.EnumerateFileSystemEntries(c)) AddSizes(f);
        }
        foreach (var c in paths) AddSizes(c);
        return total;
    }

    public async void Send(IReadOnlyList<string> paths, bool picture = false)
    {
        if (sending != null) return;
        var cts = sending = new CancellationTokenSource();
        try
        {
            await Task.Run(async () =>
            {
                var items = new List<FileItem>(); var sources = new List<string>();
                void AddSizes(string c, string name)
                {
                    cts.Token.ThrowIfCancellationRequested();
                    if (items.Count > 20000) throw new IOException(T("too many files to copy at once"));
                    var at = File.GetAttributes(c);
                    if (at.HasFlag(FileAttributes.ReparsePoint) && at.HasFlag(FileAttributes.Directory)) return; // junction: avoids copying in circles
                    if (at.HasFlag(FileAttributes.Directory))
                    {
                        items.Add(new(name, 0, true)); sources.Add(c);
                        foreach (var f in Directory.EnumerateFileSystemEntries(c)) AddSizes(f, name + "/" + Path.GetFileName(f));
                    }
                    else { items.Add(new(name, new FileInfo(c).Length, false)); sources.Add(c); }
                }
                foreach (var c in paths) AddSizes(c, Path.GetFileName(c.TrimEnd('\\')) is { Length: > 0 } n ? n : T("Drive") + " " + c[0]);
                var list = new FileList(next++, items, picture);
                var id = Id(list.id);
                while (window.CurrentCount < ChunkPacer.Window) window.Release();
                var pacing = new ChunkPacer();
                var beginning = JsonSerializer.SerializeToUtf8Bytes(list);
                // Together with the check: a cancellation always leaves after the start, or else the start does not leave.
                lock (guardLock) { cts.Token.ThrowIfCancellationRequested(); lastId = list.id; pacer = pacing; con.Send(Msg.FileStart, beginning); }
                long done = 0, total = list.Total;
                var buf = new byte[4 + ChunkPacer.Largest];
                id.CopyTo(buf, 0);
                for (int i = 0; i < items.Count; i++)
                {
                    if (items[i].folder || items[i].size == 0) continue;
                    using var f = new FileStream(sources[i], FileMode.Open, FileAccess.Read, FileShare.ReadWrite);
                    for (long remainder = items[i].size; remainder > 0;)
                    {
                        await window.WaitAsync(cts.Token);
                        int n = await f.ReadAsync(buf.AsMemory(4, (int)Math.Min(remainder, pacing.SizeText)), cts.Token);
                        if (n == 0) throw new IOException(T("the file changed while it was being copied"));
                        pacing.Sent(NowMs);
                        con.Send(Msg.FileData, buf.AsSpan(0, 4 + n));
                        remainder -= n; done += n;
                        OnProgress?.Invoke(T("Copying to the Mac"), done, total);
                    }
                }
                Interlocked.Exchange(ref waitUntil, Environment.TickCount64 + 15000);
                con.Send(Msg.FileEnd, id);
            }, cts.Token);
        }
        catch (OperationCanceledException) { }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException) { con.Send(Msg.FileCancel, default); OnFailure?.Invoke(T("Copy failed:") + " " + e.Message); }
        finally { sending = null; }
    }

    public void CancelCopy()
    {
        sending?.Cancel();
        Interlocked.Exchange(ref waitUntil, 0);
        lock (guardLock) { lastId = 0; FinishDownload(); }
        con.Send(Msg.FileCancel, default);
    }

    public void Dispose() { sending?.Cancel(); lock (guardLock) { finished = true; FinishDownload(); stream?.Break(); } MacCopy.Take(); }
}

/// Notice card over the Mac's screen, in the Windows 11 style. Does not steal the focus.
/// With a title it sits in the middle (connection lost); without one, in the corner (file copy).
sealed class NoticePanel : Form
{
    readonly MouseButton action = new(), shut = new() { Text = T("Close") };
    readonly System.Windows.Forms.Timer some = new(), turn = new() { Interval = 16 };
    string title = "", text = "";
    int part = -1, increment;
    bool waiting;
    float scale = 1;
    Rectangle rTitle, rText, rLine;
    Font fTitle = new("Segoe UI", 1), fText = new("Segoe UI", 1);
    Action? onClick;

    public NoticePanel()
    {
        FormBorderStyle = FormBorderStyle.None; ShowInTaskbar = false; StartPosition = FormStartPosition.Manual;
        AutoScaleMode = AutoScaleMode.None; DoubleBuffered = true;
        Controls.Add(action); Controls.Add(shut);
        action.Click += (_, _) => onClick?.Invoke();
        shut.Click += (_, _) => { onDecline?.Invoke(); Hide(); };
        some.Tick += (_, _) => { some.Stop(); Hide(); };
        turn.Tick += (_, _) => { increment++; Invalidate(Rectangle.Inflate(rLine, 2, 2)); };
    }

    Action? onDecline;

    /// With a title it sits in the middle; without one, in the corner. The second button only closes the card and runs its action.
    public void Present(Form owner, string t, string? button, Action? click, int perMille = -1, int seconds = 0, string? title = null, bool pending = true, string? refuse = null, Action? onDecline = null)
    {
        some.Stop(); Dress();
        pending &= title != null && perMille < 0; waiting = pending; this.onDecline = onDecline;
        shut.Text = refuse ?? T("Close");
        text = t; this.title = title ?? ""; part = perMille; onClick = click;
        action.Text = button ?? ""; action.DisplayFrame(button != null);
        action.Primary = !pending && perMille < 0;
        shut.DisplayFrame(refuse != null || title == null && perMille < 0); // only hides the notice
        Arrange(owner.DeviceDpi / 96f);
        Location = title != null
            ? new Point(owner.Left + (owner.Width - Width) / 2, owner.Top + (owner.Height - Height) / 2)
            : new Point(owner.Bounds.Right - Width - (int)(24 * scale), owner.Bounds.Bottom - Height - (int)(24 * scale));
        turn.Enabled = pending;
        if (!Visible && owner.Visible) Show(owner);
        Invalidate();
        if (seconds > 0) { some.Interval = seconds * 1000; some.Start(); }
    }

    int E(float v) => (int)Math.Round(v * scale);

    /// Everything in one column, with the same margin on all four sides; buttons at the bottom right.
    void Arrange(float fresh)
    {
        if (fresh != scale || fTitle.Unit != GraphicsUnit.Pixel)
        {
            scale = fresh;
            fTitle.Dispose(); fText.Dispose();
            fTitle = new Font("Segoe UI Semibold", 18 * scale, GraphicsUnit.Pixel);
            fText = new Font("Segoe UI", 14 * scale, GraphicsUnit.Pixel);
            action.Font = shut.Font = fText;
        }
        int m = E(24), l = E(360), util = l - 2 * m, y = m;
        rTitle = Rectangle.Empty;
        if (title != "") { rTitle = new(m, y, util, TextRenderer.MeasureText(title, fTitle, new Size(util, 0), format).Height); y = rTitle.Bottom + E(6); }
        rText = new(m, y, util, TextRenderer.MeasureText(text, fText, new Size(util, 0), format).Height); y = rText.Bottom;
        rLine = Rectangle.Empty;
        if (part >= 0 || waiting) { rLine = new(m, y + E(16), util, Math.Max(2, E(4))); y = rLine.Bottom; }
        int x = l - m;
        if (action.IsShown || shut.IsShown)
        {
            y += E(20);
            foreach (var b in new[] { shut, action })
            {
                if (!b.IsShown) continue;
                int lb = Math.Max(E(96), TextRenderer.MeasureText(b.Text, fText).Width + E(24));
                b.Bounds = new(x - lb, y, lb, E(32)); b.Radius = E(4);
                x -= lb + E(8);
            }
            y += E(32);
        }
        ClientSize = new Size(l, y + m);
    }

    const TextFormatFlags format = TextFormatFlags.WordBreak | TextFormatFlags.NoPadding | TextFormatFlags.NoPrefix | TextFormatFlags.EndEllipsis;

    protected override void OnPaint(PaintEventArgs e)
    {
        var g = e.Graphics;
        g.SmoothingMode = System.Drawing.Drawing2D.SmoothingMode.AntiAlias;
        if (title != "") TextRenderer.DrawText(g, title, fTitle, rTitle, Theme.TextColor, format);
        TextRenderer.DrawText(g, text, fText, rText, title != "" ? Theme.Muted : Theme.TextColor, format);
        if (rLine.IsEmpty) return;
        SignalBar(g, Theme.Track, rLine);
        if (part >= 0) { int c = (int)(rLine.Width * (long)Math.Clamp(part, 0, 1000) / 1000); if (c >= rLine.Height) SignalBar(g, Theme.AccentTint, new(rLine.X, rLine.Y, c, rLine.Height)); return; }
        // Goes back and forth while waiting, without promising how much is left.
        int w = rLine.Width / 3; double f = (1 - Math.Cos(increment * 0.035)) / 2;
        SignalBar(g, Theme.AccentTint, new(rLine.X + (int)((rLine.Width - w) * f), rLine.Y, w, rLine.Height));
    }

    static void SignalBar(Graphics g, Color c, Rectangle r) { using var b = new SolidBrush(c); using var p = Painter.Rounded(r, r.Height / 2f); g.FillPath(b, p); }

    sealed class MouseButton : Button
    {
        public bool Primary, IsShown = true; public int Radius = 4;
        bool about, isPressed;
        public MouseButton() { SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer, true); SetStyle(ControlStyles.Selectable, false); TabStop = false; }
        // Visible returns false while the card is hidden; IsShown keeps what was asked for.
        public void DisplayFrame(bool yes) { IsShown = yes; Visible = yes; }
        protected override void OnMouseEnter(EventArgs e) { about = true; Invalidate(); base.OnMouseEnter(e); }
        protected override void OnMouseLeave(EventArgs e) { about = isPressed = false; Invalidate(); base.OnMouseLeave(e); }
        protected override void OnMouseDown(MouseEventArgs e) { isPressed = true; Invalidate(); base.OnMouseDown(e); }
        protected override void OnMouseUp(MouseEventArgs e) { isPressed = false; Invalidate(); base.OnMouseUp(e); }
        protected override void OnPaint(PaintEventArgs e)
        {
            var g = e.Graphics; g.Clear(Theme.ErrorTint);
            var c = Primary ? (isPressed ? Theme.AccentPressed : about ? Theme.AccentHover : Theme.AccentTint) : (isPressed ? Theme.ButtonPressed : about ? Theme.ButtonHover : Theme.MouseButton);
            Painter.Box(g, new RectangleF(0, 0, Width, Height), Radius, c, Primary ? null : Theme.ButtonBorder);
            TextRenderer.DrawText(g, Text, Font, ClientRectangle, Primary ? Theme.OnAccent : Theme.TextColor, Painter.Center2);
        }
    }

    protected override void OnHandleCreated(EventArgs e) { base.OnHandleCreated(e); Dress(); }
    /// Theme colours, rounded corners and the Windows 11 outline.
    void Dress()
    {
        BackColor = Theme.ErrorTint;
        if (!IsHandleCreated) return;
        int rounded = 2, dark = Theme.Dark ? 1 : 0, color = ColorTranslator.ToWin32(Theme.ErrorTintBorder);
        DwmSetWindowAttribute(Handle, 33, ref rounded, 4); DwmSetWindowAttribute(Handle, 20, ref dark, 4); DwmSetWindowAttribute(Handle, 34, ref color, 4);
    }
    protected override void OnDpiChanged(DpiChangedEventArgs e) => e.Cancel = true; // the size follows the Mac window, in Display
    protected override void OnVisibleChanged(EventArgs e) { base.OnVisibleChanged(e); if (!Visible) turn.Stop(); }
    protected override void Dispose(bool d) { if (d) { some.Dispose(); turn.Dispose(); fTitle.Dispose(); fText.Dispose(); } base.Dispose(d); }

    public static string SizeText(long b) => b >= 1L << 30 ? $"{b / (double)(1L << 30):0.0}\u00A0GB" : b >= 1 << 20 ? $"{b / (double)(1 << 20):0.0}\u00A0MB" : $"{Math.Max(1, b / 1024)}\u00A0KB";
    protected override bool ShowWithoutActivation => true;
    protected override CreateParams CreateParams { get { var c = base.CreateParams; c.ExStyle |= 0x08000000; c.ClassStyle |= 0x00020000; return c; } }
    [System.Runtime.InteropServices.DllImport("dwmapi.dll")] static extern int DwmSetWindowAttribute(IntPtr h, int a, ref int v, int t);
}
