using System.Runtime.InteropServices;

namespace CommandRemoteDesktop;

static class Program
{
    public const string ShortName = "Command Remote Desktop";
    public static string Name => T("Command Remote Desktop Connection");

    public static Icon AppIcon { get; } = new(typeof(Program).Assembly.GetManifestResourceStream("app.ico")!);

    [STAThread]
    static void Main(string[] args)
    {
        ApplicationConfiguration.Initialize();
        if (args is ["--test", var file]) { Application.Run(new SessionWindow(null, "test", file)); return; }
        // A Mac was clicked in the taskbar menu.
        var direct = args is [RecentMacs.Command, var e] ? e : null;
        if (direct != null && RecentMacs.BringForward(direct)) return;
        Application.Run(new LoginWindow(direct));
    }
}

static class Log
{
    public static string Folder { get; set; } = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "CommandRemoteDesktop");
    static readonly Lock guardLock = new();
    public static void Write(string t)
    {
        try
        {
            lock (guardLock)
            {
                Directory.CreateDirectory(Folder);
                var path = Path.Combine(Folder, "registro.txt");
                if (File.Exists(path) && new FileInfo(path).Length > 500_000) File.Delete(path);
                File.AppendAllText(path, $"{DateTime.Now:dd/MM HH:mm:ss.fff} {t}{Environment.NewLine}");
            }
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException) { } // having no log must not crash the app
    }
}

sealed class VideoArea : Control
{
    [DllImport("user32.dll")] public static extern IntPtr SetCursor(IntPtr h);
    public event Action<short>? HorizontalWheel;
    public IntPtr CursorMac;
    public bool IsBlank = true; // until the first picture
    Image? backdrop;
    /// The Mac's desktop, blurred, while the connection completes.
    public void SetBackdrop(byte[] jpeg)
    {
        try { backdrop = new Bitmap(new MemoryStream(jpeg)); Invalidate(); } catch (ArgumentException) { }
    }
    protected override void OnResize(EventArgs e) { base.OnResize(e); if (IsBlank) Invalidate(); }
    protected override void OnPaint(PaintEventArgs e)
    {
        if (!IsBlank || Width < 1 || Height < 1) return;
        if (backdrop == null)
        {
            using var b = new System.Drawing.Drawing2D.LinearGradientBrush(ClientRectangle, Color.FromArgb(38, 70, 120), Color.FromArgb(12, 20, 38), 60f);
            e.Graphics.FillRectangle(b, ClientRectangle);
            return;
        }
        // Covers the whole window, cropping the excess; a little extra border avoids the light edge left by resizing.
        float k = Math.Max((Width + 8f) / backdrop.Width, (Height + 8f) / backdrop.Height), l = backdrop.Width * k, a = backdrop.Height * k;
        e.Graphics.InterpolationMode = System.Drawing.Drawing2D.InterpolationMode.HighQualityBilinear;
        e.Graphics.DrawImage(backdrop, (Width - l) / 2, (Height - a) / 2, l, a);
    }
    public VideoArea() { SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.UserPaint | ControlStyles.Opaque | ControlStyles.Selectable, true); }
    protected override void WndProc(ref Message m)
    {
        if (m.Msg == 0x0020 && CursorMac != IntPtr.Zero && ((long)m.LParam & 0xFFFF) == 1) { SetCursor(CursorMac); m.Result = 1; return; }
        if (m.Msg == 0x020E) { HorizontalWheel?.Invoke((short)((long)m.WParam >> 16)); return; }
        base.WndProc(ref m);
    }
}

/// The Mac's screen.
sealed class SessionWindow : Form
{
    Connection? con;
    readonly SavedMac mac;
    readonly Func<Task<Connection>>? reconnect;
    readonly Action? persist;
    readonly Size requestedSize; // the resolution the Mac should create; empty = the one it already uses
    readonly double factor; // scale: how many times larger everything looks
    int redone;
    readonly NoticePanel networkNotice = new(), connectingNotice = new();
    bool gotImage;
    bool reconnecting;
    readonly VideoArea area = new() { Dock = DockStyle.Fill };
    readonly SessionBar bar;
    readonly System.Windows.Forms.Timer clock = new() { Interval = 100 };
    readonly string name;
    readonly string? testFile;
    Video? video;
    KeyboardHook? keyboard;
    string? currentText;
    readonly MacSound? sound;
    FileTransfer? files;
    readonly NoticePanel panel = new();
    uint handledCopy, sentCopy; // number of the Windows copy the Mac already has, and of the one being sent
    uint postponedCopy; // the one that existed when connecting, or too large: only goes with Ctrl+V
    bool readingCopy, pasteOnArrival;
    bool fromMenu; // it was the "Paste" of a Mac menu that asked: the click is released over there when the copy arrives
    long lastProgress;
    NetworkQuality network = new();
    int Mbps => mac.MaxMbps > 0 ? mac.MaxMbps : network.Mbps;
    bool fullScreen, adjusted;
    readonly bool openedFullScreen; // then the maximize button goes back to full screen, as in Remote Desktop
    long showBarUntil;
    Size macScreen;
    readonly Size chosenSize; // empty = the Mac's resolution
    IntPtr cursorMac;
    public string Reason { get; private set; } = "";

    public SessionWindow(Connection? con, string name, string? testFile, SavedMac? mac = null, Func<Task<Connection>>? reconnect = null, Action? persist = null, Size requestedSize = default, double factor = 1)
    {
        this.mac = mac ?? new SavedMac(); this.reconnect = reconnect; this.persist = persist; this.requestedSize = requestedSize; this.factor = factor;
        sound = this.mac.MacSound ? new MacSound() : null;
        this.con = con; this.name = name; this.testFile = testFile;
        Text = $"{name} - {Program.ShortName}";
        Icon = Program.AppIcon;
        if (this.mac.Window.Split('x') is [var l, var a] && int.TryParse(l, out var parsedW) && int.TryParse(a, out var parsedH)) chosenSize = new Size(parsedW, parsedH);
        BackColor = Color.Black;
        ClientSize = new Size(1280, 720);
        StartPosition = FormStartPosition.CenterScreen;
        Controls.Add(area);
        bar = new SessionBar(name, () => WindowState = FormWindowState.Minimized, () => FullScreen(!fullScreen), Close, () => this.mac.MaxMbps, ChangeQuality);
        clock.Tick += (_, _) => Sync();
        openedFullScreen = this.mac.FullScreen || this.mac.Window == SavedMac.LikeMyScreen || chosenSize == Screen.FromPoint(MousePosition).Bounds.Size;
        if (openedFullScreen) Shown += (_, _) => FullScreen(true);
    }

    protected override void OnLoad(EventArgs e)
    {
        base.OnLoad(e);
        video = new Video(area.Handle, area.ClientSize.Width, area.ClientSize.Height);
        video.OnFailure = m => EndSession(m);
        video.OnConsumed = () => con?.Received();
        video.OnLost = () => con?.RequestKeyframe();
        area.SizeChanged += (_, _) => video.ResizeWindow(area.ClientSize.Width, area.ClientSize.Height);
        clock.Start();
        if (con == null) { PlayTestFile(); return; }

        keyboard = new KeyboardHook((c, d) => con?.Key(c, d), (c, t) => con?.Letter(c, t)) { BeforePaste = HoldPaste, OnToggleScreen = () => OnUi(() => FullScreen(!fullScreen)) };
        ApplyShortcuts();
        area.MouseMove += (_, m) => { var (x, y) = PositionOf(m); con?.MoveTo(x, y); };
        area.MouseDown += (_, m) => MouseClicked(m, true);
        area.MouseUp += (_, m) => MouseClicked(m, false);
        area.MouseWheel += (_, m) => con?.Wheel(0, (short)(m.Delta / 2));
        area.HorizontalWheel += d => con?.Wheel((short)(-d / 2), 0);
        try { currentText = Clipboard.GetText(); } catch (ExternalException) { }
        postponedCopy = GetClipboardSequenceNumber();
        Activated += (_, _) => SendCopyEarly();
        listeningToClipboard = true;
        AddClipboardFormatListener(Handle);
        BuildWindowMenu();
        Attach(con);
        ShowConnecting();
    }

    /// The Mac holds the picture while it unlocks the screen: the notice stays here, so the window does not look frozen.
    async void ShowConnecting()
    {
        await Task.Delay(200);
        void Put() { if (!gotImage && !IsDisposed && !reconnecting) connectingNotice.Present(this, T("Opening the Mac's desktop..."), null, null, title: T("Connecting")); }
        SizeChanged += (_, _) => Put(); Move += (_, _) => Put(); // stays centred
        Put();
    }

    /// Attaches the events of a connection, be it the first or a redone one.
    void Attach(Connection c)
    {
        con = c;
        // While no picture of this connection has appeared, it can be swapped without anyone noticing. Everything here runs on the network thread.
        bool settled = false, abandoned = false; Size got = default;
        bool IsWrong() => !settled && reconnect != null && redone < 2 && !requestedSize.IsEmpty && !got.IsEmpty && got != requestedSize;
        void Change() { var v = got; video!.ChangeScreen(v.Width, v.Height); OnUi(() => ApplyMacSize(v.Width, v.Height)); }
        c.OnScreenChanged += (l, a) => { got = new Size(l, a); if (!IsWrong()) Change(); };
        c.OnFrame += q =>
        {
            if (abandoned) return;
            if (IsWrong()) { abandoned = true; OnUi(() => Redo(c, got)); return; }
            if (!settled) { settled = true; if (got == requestedSize) redone = 0; }
            video!.Frame(q);
            if (!gotImage) { gotImage = true; OnUi(() => { connectingNotice.Hide(); area.IsBlank = false; }); }
        };
        c.OnBackdrop += d => OnUi(() => { if (area.IsBlank) area.SetBackdrop(d); });
        c.OnText += t => OnUi(() => ReceiveText(t));
        c.OnCursorChanged += (x, y, png) => OnUi(() => ChangeCursor(x, y, png));
        c.OnDropped += (reason, permanent) => OnUi(() => { if (c == con) Dropped(reason, permanent); });
        c.OnMeasured += ms => OnUi(() => { if (c == con && !reconnecting) Measured(ms); });
        if (sound != null) c.OnSound += sound.PlayPacket;
        pasteOnArrival = fromMenu = false;
        AttachFiles();
        c.Start();
        if (paused) c.Pause(true);
        if (mac.MaxMbps == 0 && network.Mbps != NetworkQuality.Initial) c.Quality(network.Mbps); // reconnected: carries on from where it was
    }

    /// The Mac could not create the screen at the requested size and sent its own monitor's, which would show black bars here.
    /// It happens when the Mac's monitor was asleep: the previous connection's screen only goes away after it wakes. The second time works.
    async void Redo(Connection c, Size got)
    {
        if (c != con || reconnecting || IsDisposed) return;
        reconnecting = true; redone++;
        Log.Write($"screen came as {got.Width}x{got.Height} instead of {requestedSize.Width}x{requestedSize.Height}: connecting again");
        files?.Dispose();
        c.Dispose(); // no goodbye: that way the Mac does not lock in between
        try
        {
            await Task.Delay(300);
            var n = await reconnect!();
            if (IsDisposed) { n.Abandon(); return; }
            reconnecting = false;
            Attach(n);
        }
        catch (Refused e) { if (!IsDisposed) { Reason = e.Message; Close(); } }
        catch (Exception e) { reconnecting = false; if (!IsDisposed) Dropped(e.Message, false); }
    }

    async void Dropped(string reason, bool permanent)
    {
        if (permanent || reconnect == null) { Reason = reason; Close(); return; }
        if (reconnecting) return;
        reconnecting = true;
        panel.Hide();
        files?.Dispose();
        var limit = DateTime.Now.AddMinutes(15);
        for (int tries = 0; !IsDisposed && DateTime.Now < limit; tries++)
        {
            connectingNotice.Hide();
            networkNotice.Present(this, T("Trying to reconnect to the Mac. When the network is back, you continue where you stopped."), T("Close"), Close, title: T("Connection lost"));
            try
            {
                var c = await reconnect();
                if (IsDisposed) { c.Abandon(); return; }
                reconnecting = false;
                networkNotice.Hide();
                Attach(c);
                Log.Write($"reconnected on attempt {tries + 1}");
                return;
            }
            catch (Refused e) { if (!IsDisposed) { Reason = e.Message; Close(); } return; }
            catch (Exception) { }
            await Task.Delay(tries < 5 ? 1000 : 4000);
        }
        if (!IsDisposed) { Reason = reason; Close(); }
    }

    bool paused;
    protected override void OnSizeChanged(EventArgs e)
    {
        base.OnSizeChanged(e);
        bool now = WindowState == FormWindowState.Minimized;
        if (now == paused) return;
        paused = now;
        con?.Pause(now);
    }

    void ChangeQuality(int mbps)
    {
        mac.MaxMbps = mbps;
        persist?.Invoke();
        if (mbps == 0) network = new NetworkQuality();
        con?.Quality(Mbps);
    }

    void Measured(int ms)
    {
        bool changed = network.Measure(ms, Environment.TickCount64 - Interlocked.Read(ref lastProgress) < 2000);
        bar.ShowSignal(network.Signal);
        if (!changed || mac.MaxMbps != 0) return;
        Log.Write($"automatic: {network.Mbps}M (delay {ms}ms)");
        con?.Quality(network.Mbps);
    }

    /// In a window, the same options of the bar are in the icon's menu, at the corner of the title.
    void BuildWindowMenu()
    {
        var h = GetSystemMenu(Handle, false);
        AppendMenu(h, 0x800, 0, null);
        AppendMenu(h, 0, 0x1000, T("Full screen") + "\tCtrl+Alt+Enter");
        for (int i = 0; i < SavedMac.Qualities.Length; i++) AppendMenu(h, 0, (nuint)(0x1010 + i * 16), T("Quality:") + " " + T(SavedMac.Qualities[i].Name));
    }

    protected override void OnActivated(EventArgs e) { base.OnActivated(e); if (keyboard != null) keyboard.Active = true; }
    protected override void OnDeactivate(EventArgs e) { base.OnDeactivate(e); if (keyboard != null) keyboard.Active = false; }

    void OnUi(Action a) { try { if (!IsDisposed) BeginInvoke(a); } catch (InvalidOperationException) { } }
    void EndSession(string reason) => OnUi(() => { Reason = reason; Close(); });

    (ushort, ushort) PositionOf(MouseEventArgs m)
    {
        var r = video!.CurrentArea;
        static ushort E(int v, int ini, int size) => (ushort)(Math.Clamp((v - ini) / (double)Math.Max(1, size - 1), 0, 1) * 65535);
        return (E(m.X, r.X, r.Width), E(m.Y, r.Y, r.Height));
    }

    void MouseClicked(MouseEventArgs m, bool pressed)
    {
        int b = m.Button switch { MouseButtons.Left => 0, MouseButtons.Right => 1, MouseButtons.Middle => 2, MouseButtons.XButton1 => 3, MouseButtons.XButton2 => 4, _ => -1 };
        if (b < 0) return;
        var (x, y) = PositionOf(m);
        con?.MouseButton((byte)b, pressed, x, y);
    }

    void ApplyShortcuts()
    {
        if (keyboard != null) keyboard.ShortcutsOnWindows = mac.Shortcuts == ShortcutTarget.ThisComputer || mac.Shortcuts == ShortcutTarget.OnlyInFullScreen && !fullScreen;
    }

    void FullScreen(bool turnOn)
    {
        fullScreen = turnOn;
        ApplyShortcuts();
        if (turnOn)
        {
            WindowState = FormWindowState.Normal;
            FormBorderStyle = FormBorderStyle.None;
            Bounds = Screen.FromControl(this).Bounds;
            showBarUntil = Environment.TickCount64 + 3000; // as in Remote Desktop: shows for a moment and then retracts
        }
        else
        {
            bar.Hide();
            FormBorderStyle = FormBorderStyle.Sizable;
            FitWindow();
        }
    }

    /// On the first picture, the window opens at the chosen size or at the Mac's exact resolution (one pixel for each pixel).
    void ApplyMacSize(int l, int a)
    {
        bool changed = macScreen != new Size(l, a);
        macScreen = new Size(l, a);
        if ((!adjusted || changed) && !fullScreen && WindowState == FormWindowState.Normal) FitWindow();
        adjusted = true;
    }

    void FitWindow()
    {
        var a = Screen.FromControl(this).WorkingArea;
        var border = Size - ClientSize;
        var wants = !chosenSize.IsEmpty ? chosenSize : macScreen.IsEmpty ? new Size(1280, 720) : factor > 1 && macScreen == requestedSize ? (macScreen * (float)(factor / 2)).ToSize() : macScreen;
        double e = Math.Min(1, Math.Min((a.Width - border.Width) / (double)wants.Width, (a.Height - border.Height) / (double)wants.Height));
        ClientSize = new Size((int)(wants.Width * e), (int)(wants.Height * e));
        Location = new Point(a.X + (a.Width - Width) / 2, a.Y + (a.Height - Height) / 2);
    }

    void ChangeCursor(int x, int y, byte[] png)
    {
        try
        {
            using var readImage = new Bitmap(new MemoryStream(png));
            // The Mac sends the cursor at 100%: it grows along with the rest.
            using var img = factor > 1 ? new Bitmap((int)Math.Round(readImage.Width * factor), (int)Math.Round(readImage.Height * factor)) : new Bitmap(readImage);
            if (factor > 1)
            {
                using var g = Graphics.FromImage(img);
                g.InterpolationMode = System.Drawing.Drawing2D.InterpolationMode.HighQualityBicubic; g.PixelOffsetMode = System.Drawing.Drawing2D.PixelOffsetMode.HighQuality;
                g.DrawImage(readImage, 0, 0, img.Width, img.Height);
                x = (int)Math.Round(x * factor); y = (int)Math.Round(y * factor);
            }
            var h = img.GetHicon();
            GetIconInfo(h, out var ii);
            ii.fIcon = false; ii.x = x; ii.y = y;
            var created = CreateIconIndirect(ref ii);
            DeleteObject(ii.mask); DeleteObject(ii.color); DestroyIcon(h);
            if (created == IntPtr.Zero) return;
            area.CursorMac = created;
            if (area.ClientRectangle.Contains(area.PointToClient(MousePosition)) && ActiveForm == this) VideoArea.SetCursor(created);
            Log.Write($"cursor {img.Width}x{img.Height}");
            if (cursorMac != IntPtr.Zero) DestroyIcon(cursorMac);
            cursorMac = created;
        }
        catch (Exception e) when (e is ArgumentException or ExternalException) { Log.Write("cursor: " + e.Message); }
    }

    void Sync()
    {
        if (bar.Pinned && fullScreen && bar.Visible && WindowState != FormWindowState.Minimized) return;
        if (!fullScreen || WindowState == FormWindowState.Minimized || ActiveForm != this) { if (bar.Visible && !bar.MenuOpen && !bar.Bounds.Contains(MousePosition)) bar.Hide(); return; }
        var p = MousePosition;
        bool atTop = p.Y <= Top + 1 && Math.Abs(p.X - (Left + Width / 2)) < Width / 4;
        bool wanted = atTop || bar.Pinned || Environment.TickCount64 < showBarUntil;
        if (wanted && !bar.Visible)
        {
            bar.Appear(this, Bounds);
        }
        else if (!wanted && bar.Visible && !bar.MenuOpen && !Rectangle.Inflate(bar.Bounds, 40, 40).Contains(p)) bar.Hide();
    }

    void AttachFiles()
    {
        var files = this.files = new FileTransfer(con!);
        con!.OnPasteFromMenu += () => OnUi(PasteFromMenu);
        files.OnFailure += m => OnUi(() => { GiveUp(); if (handledCopy != sentCopy) postponedCopy = sentCopy; Log.Write(m); panel.Present(this, m, null, null, seconds: 8); });
        files.OnProgress += (t, done, total) =>
        {
            long now = Environment.TickCount64;
            if (now - Interlocked.Read(ref lastProgress) < 150) return;
            Interlocked.Exchange(ref lastProgress, now);
            if (t == "" || !pasteOnArrival) return; // as in Remote Desktop: only shows when someone is waiting to paste
            OnUi(() => { if (pasteOnArrival) panel.Present(this, T("{0} of {1}", NoticePanel.SizeText(done), NoticePanel.SizeText(total)), T("Cancel"), () => { GiveUp(); postponedCopy = sentCopy; files.CancelCopy(); panel.Hide(); }, (int)(done * 1000 / Math.Max(1, total)), title: t); });
        };
        files.OnArrivedOnMac += () => OnUi(() =>
        {
            handledCopy = sentCopy;
            panel.Hide();
            Log.Write("copy: delivered to the Mac");
            if (GetClipboardSequenceNumber() != sentCopy && !readingCopy) // something else was copied already
            {
                if (IsClipboardFormatAvailable(13) && currentText is { } t) con?.TextColor(t.Replace("\r\n", "\n")); else SendCopyEarly();
                if (readingCopy) return; // the new one is on its way, and pastes when it arrives
            }
            if (pasteOnArrival) PasteOnMac(); // now it can
        });
        files.OnOffer += l => OnUi(() =>
        {
            if (!mac.CopyItems) return;
            handledCopy = GetClipboardSequenceNumber(); // what counts now is what was copied on the Mac
            // Small copies come right away and paste even in programs that only accept ready files. The rest comes when pasted, with the Windows copy window.
            if (!files.Pasting && (l.picture || l.Total <= (Mbps <= 6 ? 3 : 20) * 1024L * 1024)) { files.Lower(); return; }
            try { if (files.Promise() is > 0 and var n) handledCopy = n; } catch (IOException e) { panel.Present(this, T("Copy failed:") + " " + e.Message, null, null, seconds: 8); }
        });
        files.OnArrivedOnWindows += (c, picture) => OnUi(() =>
        {
            if (picture)
            {
                try { ClipboardImages.Place(File.ReadAllBytes(c[0])); handledCopy = GetClipboardSequenceNumber(); }
                catch (Exception e) when (e is ExternalException or IOException or ArgumentException or OutOfMemoryException) { Log.Write("picture from the Mac: " + e.Message); panel.Hide(); }
                return;
            }
            var list = new System.Collections.Specialized.StringCollection();
            list.AddRange(c.ToArray());
            try { Clipboard.SetFileDropList(list); handledCopy = GetClipboardSequenceNumber(); } catch (ExternalException) { }
        });
    }

    /// Runs inside the keyboard hook: only decides, and leaves the sending for later.
    bool HoldPaste()
    {
        if (reconnecting) return true;
        if (!mac.CopyItems) return false; // paste whatever is copied on the Mac itself
        if (files!.Sending || readingCopy) { pasteOnArrival = true; return true; } // already on its way: paste as soon as it arrives
        // Looks at what is copied now, instead of trusting the Windows notification at the time of Ctrl+C.
        uint copy = GetClipboardSequenceNumber();
        if (copy == handledCopy || !ClipboardImages.Copied() && !IsClipboardFormatAvailable(15)) return false;
        pasteOnArrival = readingCopy = true;
        OnUi(() => SendCopy(copy));
        return true;
    }

    void GiveUp()
    {
        pasteOnArrival = false;
        if (fromMenu) con?.ReleaseMenu();
        fromMenu = false;
    }

    /// "Paste" was clicked in a Mac menu, which held the click: send the copy, and it lets go when it arrives.
    void PasteFromMenu()
    {
        if (reconnecting) return; // the new connection releases it already
        fromMenu = true;
        uint copy = GetClipboardSequenceNumber();
        if (files is { Sending: true } || readingCopy) { pasteOnArrival = true; return; }
        if (!mac.CopyItems || copy == handledCopy || !ClipboardImages.Copied() && !IsClipboardFormatAvailable(15)) { GiveUp(); return; }
        pasteOnArrival = readingCopy = true;
        SendCopy(copy);
    }

    void PasteOnMac()
    {
        pasteOnArrival = false;
        if (fromMenu) { fromMenu = false; return; }
        if (con is not { } k) return;
        k.Key(55, true); k.Key(9, true); k.Key(9, false); k.Key(55, false);
    }

    /// Files or a picture were copied and the person came back to this window: send now, so the "Paste" of the Mac menus works too.
    void SendCopyEarly()
    {
        if (!mac.CopyItems || reconnecting || !gotImage || files == null || readingCopy || ActiveForm != this) return;
        uint copy = GetClipboardSequenceNumber();
        if (copy == handledCopy || copy == postponedCopy || files.Sending && copy == sentCopy) return;
        if (!ClipboardImages.Copied() && !IsClipboardFormatAvailable(15)) return;
        readingCopy = true;
        SendCopy(copy);
    }

    long HomeLimit => (Mbps <= 6 ? 3 : 25) * 1024L * 1024;

    async void SendCopy(uint copy)
    {
        try
        {
            if (files is { Sending: true } a) // something else was copied along the way
            {
                a.CancelCopy();
                for (int tries = 0; tries < 40 && a.Sending; tries++) await Task.Delay(25);
            }
            bool picture = ClipboardImages.Copied(), didRead = false;
            Func<byte[]>? read = null; List<string> c = [];
            for (int tries = 0; !didRead && tries < 10; tries++) // another program may have the clipboard open
            {
                try { if (picture) read = ClipboardImages.Read(); else c = [.. Clipboard.GetFileDropList().Cast<string>()]; didRead = true; } catch (ExternalException) { await Task.Delay(50); }
            }
            if (IsDisposed || files == null || reconnecting) return;
            if (!didRead || picture && read == null)
            {
                Log.Write($"copy not read: picture={picture} read={didRead}");
                if (pasteOnArrival) panel.Present(this, T("Another program is using the clipboard. Press Ctrl+V again."), null, null, seconds: 6);
                GiveUp();
                return;
            }
            // They came from the Mac itself: they are already copied there.
            if (!picture && (c.Count == 0 || c[0].StartsWith(FileTransfer.Root, StringComparison.OrdinalIgnoreCase))) { handledCopy = copy; if (fromMenu) GiveUp(); else if (pasteOnArrival) PasteOnMac(); return; }
            if (pasteOnArrival) panel.Present(this, T("Preparing the copy to the Mac..."), null, null, title: T("Copying to the Mac"));
            if (picture)
            {
                var path = Path.Combine(FileTransfer.Root, Guid.NewGuid().ToString("N"), T("Image") + ".png");
                await Task.Run(() => { var b = read!(); Directory.CreateDirectory(Path.GetDirectoryName(path)!); File.WriteAllBytes(path, b); });
                c = [path];
            }
            long limit = HomeLimit, size = await Task.Run(() => FileTransfer.SizeText(c, limit));
            if (IsDisposed || files == null || reconnecting) return;
            if (size > limit && !pasteOnArrival)
            {
                // Copying only marks it: a large one goes when pasted, with Ctrl+V or the Mac's menu.
                postponedCopy = copy;
                if (copy == GetClipboardSequenceNumber()) con?.NotifyPendingCopy();
                Log.Write("copy: large, waiting to be pasted");
                return;
            }
            Log.Write($"copy: sending {(picture ? "picture" : c.Count + " item(s)")}, {(pasteOnArrival ? "to paste" : "ahead of time")}");
            sentCopy = copy;
            files.Send(c, picture);
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException or ExternalException)
        {
            Log.Write("copy: " + e.Message);
            if (pasteOnArrival) panel.Present(this, T("Copy failed:") + " " + e.Message, null, null, seconds: 8);
            GiveUp(); postponedCopy = copy;
        }
        finally { readingCopy = false; }
    }

    bool listeningToClipboard;
    /// If Windows recreates the window, the clipboard notification must be requested again.
    protected override void OnHandleCreated(EventArgs e) { base.OnHandleCreated(e); Theme.Window(this, false); foreach (var mark in new[] { mac.Address, mac.Identity }) if (mark != "") RecentMacs.SetMark(this, mark); if (listeningToClipboard) AddClipboardFormatListener(Handle); }

    async void CopiedText()
    {
        if (!mac.CopyItems) return;
        for (int tries = 0; tries < 10 && !IsDisposed; tries++)
        {
            try
            {
                if (IsClipboardFormatAvailable(15)) { currentText = null; SendCopyEarly(); return; }
                if (ClipboardImages.Copied()) { currentText = null; SendCopyEarly(); return; }
                // Password managers mark what must not be spread.
                if (!Clipboard.ContainsText() || (Clipboard.GetDataObject()?.GetDataPresent("ExcludeClipboardContentFromMonitorProcessing") ?? false)) return;
                var t = Clipboard.GetText();
                if (t != "" && t != currentText && t.Length < 1_500_000) { currentText = t; if (files is { Sending: true } a) { GiveUp(); a.CancelCopy(); panel.Hide(); } con?.TextColor(t.Replace("\r\n", "\n")); }
                return;
            }
            catch (ExternalException) { await Task.Delay(50); }
        }
    }

    /// The Mac breaks lines with \n only, and some Windows programs would join everything.
    public static string WindowsLines(string t) => t.Replace("\r\n", "\n").Replace("\n", "\r\n");

    void ReceiveText(string t)
    {
        t = WindowsLines(t);
        if (!mac.CopyItems || t == "" || t == currentText) return;
        currentText = t;
        try { Clipboard.SetText(t); } catch (ExternalException) { }
    }

    protected override void WndProc(ref Message m)
    {
        if (m.Msg == 0x0112) // title menu
        {
            int op = (int)m.WParam & 0xFFF0;
            if (op == 0x1000 || op == 0xF030 && openedFullScreen) { FullScreen(true); return; } // 0xF030 = maximize, or a double click on the title
            if (op >= 0x1010 && op < 0x1010 + SavedMac.Qualities.Length * 16) { ChangeQuality(SavedMac.Qualities[(op - 0x1010) / 16].Mbps); return; }
        }
        if (m.Msg == 0x031D && con != null) CopiedText(); // something was copied on Windows
        base.WndProc(ref m);
    }

    protected override void OnFormClosed(FormClosedEventArgs e)
    {
        clock.Stop();
        RemoveClipboardFormatListener(Handle);
        keyboard?.Dispose();
        Hide(); // the goodbye can take a moment in the middle of a copy
        con?.SayGoodbye();
        con?.Dispose();
        video?.Dispose();
        bar.Dispose();
        files?.Dispose();
        panel.Dispose();
        networkNotice.Dispose();
        connectingNotice.Dispose();
        sound?.Dispose();
        base.OnFormClosed(e);
        if (cursorMac != IntPtr.Zero) DestroyIcon(cursorMac);
    }

    /// Plays a local .h265 file, to check decoding, colours and drawing without the Mac.
    void PlayTestFile()
    {
        video!.ChangeScreen(1920, 1080);
        var d = File.ReadAllBytes(testFile!);
        var frames = new List<byte[]>();
        int ini = 0;
        bool hasImage = false, key = false;
        for (int i = 0; i + 5 < d.Length; i++)
        {
            if (d[i] != 0 || d[i + 1] != 0 || d[i + 2] != 1) continue;
            int kind = (d[i + 3] >> 1) & 63, cut = i > 0 && d[i - 1] == 0 ? i - 1 : i;
            bool picture = kind < 32, starts = !picture || (d[i + 5] & 0x80) != 0;
            if (hasImage && starts) { frames.Add([(byte)(key ? 1 : 0), .. d[ini..cut]]); ini = cut; hasImage = key = false; }
            if (picture) { hasImage = true; key |= kind is >= 16 and <= 21; }
            i += 3;
        }
        frames.Add([(byte)(key ? 1 : 0), .. d[ini..]]);
        new Thread(() =>
        {
            foreach (var q in frames) { video.Frame(q); Thread.Sleep(16); }
            Thread.Sleep(500);
            Log.Write($"test: {frames.Count} frames, {video.Decoded} decoded, {video.ShownCount} shown");
        }) { IsBackground = true }.Start();
    }

    [StructLayout(LayoutKind.Sequential)] struct IconInfo { public bool fIcon; public int x, y; public IntPtr mask, color; }
    [DllImport("user32.dll")] static extern IntPtr GetSystemMenu(IntPtr h, bool goBack);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern bool AppendMenu(IntPtr m, uint f, nuint id, string? t);
    [DllImport("user32.dll")] static extern bool GetIconInfo(IntPtr h, out IconInfo i);
    [DllImport("user32.dll")] static extern IntPtr CreateIconIndirect(ref IconInfo i);
    [DllImport("user32.dll")] static extern bool DestroyIcon(IntPtr h);
    [DllImport("gdi32.dll")] static extern bool DeleteObject(IntPtr h);
    [DllImport("user32.dll")] static extern uint GetClipboardSequenceNumber();
    [DllImport("user32.dll")] static extern bool IsClipboardFormatAvailable(uint format);
    [DllImport("user32.dll")] static extern bool AddClipboardFormatListener(IntPtr h);
    [DllImport("user32.dll")] static extern bool RemoveClipboardFormatListener(IntPtr h);
}
