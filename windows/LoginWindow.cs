using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using System.Text.Json.Serialization;

namespace CommandRemoteDesktop;

/// Where Alt+Tab, the Windows key and company go.
enum ShortcutTarget { OnTheMac, ThisComputer, OnlyInFullScreen }

/// What is stored about each Mac. The JSON names are part of the saved file: do not change them.
sealed class SavedMac
{
    [JsonPropertyName("Endereco")] public string Address { get; set; } = "";
    [JsonPropertyName("Nome")] public string Name { get; set; } = ""; // what the person calls this Mac; empty = show the address
    [JsonPropertyName("Identidade")] public string Identity { get; set; } = ""; // fingerprint of the Mac's certificate, checked by the person the first time
    [JsonPropertyName("Usuario")] public string User { get; set; } = "";
    [JsonPropertyName("Senha")] public string Password { get; set; } = ""; // encrypted by Windows (DPAPI): only opens for this account on this machine
    [JsonPropertyName("TelaCheia")] public bool FullScreen { get; set; }
    [JsonPropertyName("Janela")] public string Window { get; set; } = ""; // "1600x900" = the Mac switches to it; empty = leave the one it already uses
    [JsonPropertyName("Escala")] public int Scale { get; set; } // in %, as in Windows; 0 = same as Windows
    [JsonPropertyName("MaxMbps")] public int MaxMbps { get; set; } // 0 = automatic
    [JsonPropertyName("Som")] public bool MacSound { get; set; } = true;
    [JsonPropertyName("Copiar")] public bool CopyItems { get; set; } = true;
    [JsonPropertyName("Teclas")] public ShortcutTarget Shortcuts { get; set; } = ShortcutTarget.OnTheMac;
    [JsonPropertyName("Bloquear")] public bool Lock { get; set; } = true;
    [JsonPropertyName("Tolerancia")] public int Grace { get; set; } = 60; // seconds the Mac waits unlocked when the network drops; 0 = lock at once
    [JsonPropertyName("ApagarMonitor")] public bool BlackOutMonitor { get; set; } = true;
    [JsonPropertyName("ForaDosRecentes")] public bool HiddenFromRecents { get; set; } // removed from the taskbar list; returns on the next connection

    public string Caption() => Name != "" ? Name : Address;
    public string InList() => Name != "" ? $"{Address} ({Name})" : Address;

    /// The Mac creates a virtual screen the size of this monitor.
    public const string LikeMyScreen = "tela";
    public static readonly (string Name, int Mbps)[] Qualities = [("Automatic", 0), ("Best (home network)", 80), ("Balanced (Wi-Fi away from home)", 25), ("Data saver (4G/5G)", 6)];

    /// To make everything larger and sharp, the Mac draws in Retina (twice the points) on a smaller desktop, and here the picture is reduced to fit.
    /// Returns the points the Mac will send and how many times larger everything gets. The limits are those of Command Remote Desktop.
    public static (Size Points, bool Retina, double Factor) ScaledSize(Size screen, int scale)
    {
        if (scale <= 100) return (new Size(screen.Width & ~1, screen.Height & ~1), false, 1);
        double l = screen.Width * 200.0 / scale, a = screen.Height * 200.0 / scale;
        double k = Math.Min(1, Math.Min(5120 / l, 2880 / a));
        k = Math.Max(k, Math.Max(800 / l, 600 / a));
        var p = new Size((int)(l * k + 0.01) & ~3, (int)(a * k + 0.01) & ~3);
        return (p, true, 2.0 * screen.Width / p.Width);
    }

    public string ReadPassword()
    {
        try { return Password == "" ? "" : Encoding.UTF8.GetString(ProtectedData.Unprotect(Convert.FromBase64String(Password), null, DataProtectionScope.CurrentUser)); }
        catch (Exception) { return ""; }
    }
    public void SavePassword(string s) =>
        Password = s == "" ? "" : Convert.ToBase64String(ProtectedData.Protect(Encoding.UTF8.GetBytes(s), null, DataProtectionScope.CurrentUser));
}

sealed class Config
{
    [JsonPropertyName("Maquinas")] public List<SavedMac> Macs { get; set; } = []; // most recent first
    [JsonPropertyName("Tema")] public ThemeMode Theme { get; set; }
    [JsonPropertyName("AvisarVersao")] public bool NotifyVersion { get; set; } = true;
    [JsonPropertyName("VersaoConsultada")] public DateTime VersionCheckedAt { get; set; } // when GitHub was last asked
    [JsonPropertyName("VersaoVista")] public string LatestVersionSeen { get; set; } = "";
    static string ConfigPath => Path.Combine(Log.Folder, "config.json");
    static string SoundReserve => ConfigPath + ".reserva"; // same as the main one, for when that gets damaged
    static string DamagedPath => ConfigPath + ".danificado";
    bool unread; // the file exists and did not open: saving over it would erase the stored Macs
    static string Legacy => Path.Combine(Path.GetDirectoryName(Log.Folder)!, "MacRemoto", "config.json");

    public static Config Read()
    {
        // On the first run, brings the Macs of whoever used the app under its old name.
        foreach (var path in new[] { ConfigPath, SoundReserve, Legacy })
        {
            try
            {
                if (Open(path) is not { } c) continue;
                if (path == SoundReserve) Log.Write("config: read from the backup");
                return c;
            }
            catch (Exception e) when (e is IOException or UnauthorizedAccessException) { Log.Write("config: " + e.Message); return new() { unread = true }; }
            catch (JsonException e)
            {
                Log.Write($"config: {Path.GetFileName(path)} damaged: {e.Message}");
                try { if (path == ConfigPath) File.Copy(path, DamagedPath, true); } catch (Exception x) when (x is IOException or UnauthorizedAccessException) { }
            }
        }
        return new();
    }

    /// The damaged file is kept for recovery, but may hold the (encrypted) password of a Mac the person asked to remove.
    public static void ForgetDamaged()
    {
        try { File.Delete(DamagedPath); } catch (Exception e) when (e is IOException or UnauthorizedAccessException) { Log.Write("config: " + e.Message); }
    }

    /// null = does not exist. Another program (antivirus, backup) may have the file open: insist a little.
    static Config? Open(string path)
    {
        string text;
        for (int tries = 0; ; tries++)
        {
            try { text = File.ReadAllText(path); break; }
            catch (Exception e) when (e is FileNotFoundException or DirectoryNotFoundException) { return null; }
            catch (IOException) when (tries < 10) { Thread.Sleep(30); }
        }
        var c = JsonSerializer.Deserialize<Config>(text);
        if (c?.Macs == null) throw new JsonException("no content");
        if (c.Macs.Count == 0) // old format, with a single Mac
        {
            var m = JsonSerializer.Deserialize<SavedMac>(text);
            if (m is { Address: not "" }) c.Macs.Add(m);
        }
        return c;
    }
    /// Saves alongside and swaps in one go: if the power fails halfway, one of the two files is whole.
    /// The backup is always written the same, so as not to keep the password of a Mac the person removed.
    public void Save()
    {
        if (unread) { Log.Write("config: not saved, because the stored one did not open"); return; }
        try
        {
            Directory.CreateDirectory(Log.Folder);
            var d = JsonSerializer.SerializeToUtf8Bytes(this, new JsonSerializerOptions { WriteIndented = true });
            foreach (var path in new[] { ConfigPath, SoundReserve })
            {
                var created = $"{path}.{Environment.ProcessId}.novo";
                using (var f = File.Create(created)) { f.Write(d); f.Flush(true); }
                for (int tries = 0; ; tries++)
                {
                    try { File.Move(created, path, true); break; }
                    catch (Exception e) when (e is IOException or UnauthorizedAccessException)
                    {
                        if (tries < 10) { Thread.Sleep(30); continue; }
                        File.Delete(created);
                        throw;
                    }
                }
            }
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException) { Log.Write("config: " + e.Message); }
    }
}

/// First window: opens compact, like Remote Desktop Connection, with the Windows 11 look.
sealed class LoginWindow : Form
{
    sealed record Choice<T>(string Name, T Val) { public override string ToString() => Name; }

    Config cfg = Config.Read();
    readonly FieldWin address = new(), user = new(), password = new(), alias = new();
    readonly CheckWin remember = new() { Text = T("Remember my password") };
    readonly ListWin window = new(), quality = new(), keys = new(), theme = new(), scale = new(), lockOnExit = new();
    readonly SwitchWin fullScreen = new(), sound = new(), copyItems = new(), blackOut = new(), notifyVersion = new();
    readonly ButtonWin forget = new() { Text = T("Remove this computer"), ButtonLook = ButtonLook.Subtle, ArrowOf = "\uE74D", Drawings = 16, AccessibleDescription = T("Deletes the saved address, password and options.") }, display = new() { ButtonLook = ButtonLook.Subtle }, update = new() { ButtonLook = ButtonLook.Subtle, Visible = false }, connect = new() { Text = T("Connect"), ButtonLook = ButtonLook.Primary };
    readonly NoticeWin notice = new() { Visible = false };
    readonly Panel footer = new();
    readonly Label toEveryone = new() { Text = T("These two options apply to every Mac."), UseMnemonic = false };
    readonly CardWin logon = new();
    readonly (FieldWin Field, Label Name)[] fields;
    readonly (TabWin MouseButton, Panel Page, CardWin[] Cards)[] tabs;
    readonly Bitmap icon;
    Font fNormal = new("Segoe UI", 1), fSmall = new("Segoe UI", 1), fTitle = new("Segoe UI", 1), fSemibold = new("Segoe UI", 1);
    readonly System.Windows.Forms.Timer cleanup = new() { Interval = 600_000 }; // this window exists for as long as the app is open
    bool openFile;

    /// `direct`: the Mac chosen in the taskbar menu, to connect without asking anything.
    public LoginWindow(string? direct = null)
    {
        Theme.Mode = cfg.Theme;
        Text = Program.Name;
        Icon = Program.AppIcon;
        using (var large = new Icon(Program.AppIcon, 256, 256)) icon = large.ToBitmap();
        AutoScaleMode = AutoScaleMode.None; // the sizes come from Arrange
        FormBorderStyle = FormBorderStyle.FixedSingle;
        MaximizeBox = false;
        StartPosition = FormStartPosition.CenterScreen;
        DoubleBuffered = true;

        password.Box.UseSystemPasswordChar = true;
        alias.Box.MaxLength = 40; alias.Box.AccessibleName = T("Name of this Mac");
        address.Box.AutoCompleteMode = AutoCompleteMode.Append; address.Box.AutoCompleteSource = AutoCompleteSource.CustomSource;
        fields = [.. new[] { (address, T("Computer")), (user, T("User name")), (password, T("Password")) }.Select(c => (c.Item1, new Label { Text = c.Item2 }))];
        foreach (var (c, n) in fields) { c.Box.AccessibleName = n.Text; logon.Controls.Add(n); logon.Controls.Add(c); }
        logon.Controls.Add(remember); logon.Controls.Add(forget);

        tabs =
        [
            OptionTab(T("General"), logon, new("\uE8AC", T("Name of this Mac"), T("Shown next to the address."), alias)),
            OptionTab(T("Display"), new("\uE7F4", T("Resolution"), T("Size of the Mac's screen."), window),
                new("\uE8E9", T("Scale"), T("Size of text, menus and windows."), scale),
                new("\uE740", T("Open in full screen"), T("Move the mouse to the top to see the bar."), fullScreen),
                new("\uE870", T("Quality"), T("Pick what suits your internet."), quality)),
            OptionTab(T("Local Resources"), new("\uE765", T("Key combinations"), T("Where Alt+Tab and the Windows key act."), keys),
                new("\uE77F", T("Clipboard"), T("Copy text, pictures and files between the two."), copyItems),
                new("\uE767", T("Mac sound"), T("Play the Mac's sound on this computer."), sound)),
            OptionTab(T("Privacy"), new("\uE72E", T("Lock when I disconnect"), T("Closing the window locks it at once."), lockOnExit),
                new("\uE7E8", T("Black out the Mac's monitor"), T("It stays black while you use it from here."), blackOut)),
            OptionTab(T("App"), new("\uE793", T("App theme"), T("Light or dark."), theme),
                new("\uE895", T("Tell me about new versions"), T("Asks GitHub once a day. Installs nothing."), notifyVersion)),
        ];
        tabs[^1].Page.Controls.Add(toEveryone);
        foreach (var a in tabs) Controls.Add(a.MouseButton);
        foreach (var a in tabs) Controls.Add(a.Page);
        footer.Controls.Add(display); footer.Controls.Add(update); footer.Controls.Add(connect);
        footer.Paint += (_, e) => { using var p = new Pen(Theme.Line); e.Graphics.DrawLine(p, 0, 0, footer.Width, 0); };
        Controls.Add(notice); Controls.Add(footer);
        AcceptButton = connect;

        FillResolutions();
        LocationChanged += (_, _) => FillResolutions(); // moved to another monitor
        foreach (var (name, v) in new[] { ("On the Mac", ShortcutTarget.OnTheMac), ("On this computer", ShortcutTarget.ThisComputer), ("Only when using the full screen", ShortcutTarget.OnlyInFullScreen) }) keys.Items.Add(new Choice<ShortcutTarget>(T(name), v));
        foreach (var (name, s) in new[] { ("Always at once", 0), ("Wait 1 min if network drops", 60), ("Wait 5 min if network drops", 300), ("Never lock", -1) }) lockOnExit.Items.Add(new Choice<int>(T(name), s));
        foreach (var (name, mbps) in SavedMac.Qualities) quality.Items.Add(new Choice<int>(T(name), mbps));
        foreach (var (name, v) in new[] { ("Same as Windows", ThemeMode.Windows), ("Light", ThemeMode.Light), ("Dark", ThemeMode.Dark) }) theme.Items.Add(new Choice<ThemeMode>(T(name), v));
        theme.SelectedItem = theme.Items.Cast<Choice<ThemeMode>>().FirstOrDefault(o => o.Val == cfg.Theme) ?? theme.Items[0];
        theme.SelectedIndexChanged += (_, _) => { cfg = Config.Read(); cfg.Theme = Theme.Mode = ((Choice<ThemeMode>)theme.SelectedItem!).Val; cfg.Save(); };
        notifyVersion.Checked = cfg.NotifyVersion;
        notifyVersion.CheckedChanged += async (_, _) => { cfg = Config.Read(); cfg.NotifyVersion = notifyVersion.Checked; cfg.Save(); await CheckVersion(); };
        update.Click += (_, _) => UpdateCheck.OpenPage();
        window.SelectedIndexChanged += (_, _) =>
        {
            var v = (window.SelectedItem as Choice<string>)?.Val;
            fullScreen.Enabled = v != SavedMac.LikeMyScreen;
            scale.Enabled = v != ""; // with the Mac's own resolution, whatever is set there applies
        };
        foreach (var v in new[] { 0, 100, 125, 150, 175, 200 }) scale.Items.Add(new Choice<int>($"{v}%", v));
        LabelScale();
        DpiChanged += (_, _) => LabelScale();

        address.Chosen += LoadFields;
        address.Box.Leave += (_, _) => VerifyAddress();
        address.Box.Enter += (_, _) => { if (IsHandleCreated) BeginInvoke(address.Box.SelectAll); }; // typing replaces everything, address and name
        alias.Box.Leave += (_, _) => SaveName();
        FormClosing += (_, _) => SaveName();
        display.Click += (_, _) => ShowOptions(!openFile);
        forget.Click += (_, _) => Forget();
        connect.Click += async (_, _) => await Connect();
        Shown += async (_, _) =>
        {
            FocusField();
            ShowRecents();
            _ = CheckVersion();
            FileTransfer.Cleanup(); cleanup.Tick += (_, _) => FileTransfer.Cleanup(); cleanup.Start();
            if (direct != null && Find(direct) != null && password.Text != "") await Connect();
        };
        Theme.Changed += PaintAll;

        FillList();
        LoadFields(direct ?? cfg.Macs.FirstOrDefault()?.Address ?? "");
        if (direct != null && address.Text == "") address.Text = direct; // no longer stored
        PaintAll();
        ShowOptions(false);
    }

    (TabWin, Panel, CardWin[]) OptionTab(string name, params CardWin[] cards)
    {
        var b = new TabWin { Text = name }; var p = new Panel();
        p.Controls.AddRange(cards);
        b.CheckedChanged += (_, _) => p.Visible = b.Checked;
        return (b, p, cards);
    }

    protected override void OnHandleCreated(EventArgs e) { base.OnHandleCreated(e); Theme.Window(this, true); }
    protected override void OnLoad(EventArgs e) { base.OnLoad(e); LabelScale(); Arrange(); }
    protected override void OnDpiChanged(DpiChangedEventArgs e) { base.OnDpiChanged(e); Arrange(); }
    protected override void WndProc(ref Message m)
    {
        base.WndProc(ref m);
        if (m.Msg == 0x1A && m.LParam != 0 && System.Runtime.InteropServices.Marshal.PtrToStringUni(m.LParam) == "ImmersiveColorSet") Theme.Reload(); // the Windows theme changed
    }
    protected override bool ProcessCmdKey(ref Message m, Keys k)
    {
        if (!openFile || k is not (Keys.Control | Keys.Tab) and not (Keys.Control | Keys.Shift | Keys.Tab)) return base.ProcessCmdKey(ref m, k);
        int i = Array.FindIndex(tabs, a => a.MouseButton.Checked);
        var b = tabs[(i + (k.HasFlag(Keys.Shift) ? tabs.Length - 1 : 1)) % tabs.Length].MouseButton; b.Checked = true; b.Focus();
        return true;
    }

    void PaintAll()
    {
        BackColor = Theme.Backdrop; ForeColor = Theme.TextColor; footer.BackColor = Theme.Footer;
        foreach (var a in tabs) { a.Page.BackColor = Theme.Backdrop; foreach (var c in a.Cards) c.PaintAll(); }
        foreach (var (c, n) in fields) { c.PaintAll(); n.ForeColor = Theme.TextColor; }
        alias.PaintAll(); toEveryone.ForeColor = Theme.Muted;
        if (IsHandleCreated) Theme.Window(this, true);
        Invalidate(true);
    }

    /// Puts everything in place, at the monitor's text size. The window always has the same width and only grows downwards.
    void Arrange()
    {
        int E(float v) => Painter.E(this, v);
        SuspendLayout();
        if (fNormal.Unit != GraphicsUnit.Pixel || fNormal.Size != E(14))
        {
            var stale = new[] { fNormal, fSmall, fTitle, fSemibold };
            fNormal = new("Segoe UI", E(14), GraphicsUnit.Pixel); fSmall = new("Segoe UI", E(12), GraphicsUnit.Pixel);
            fTitle = new("Segoe UI Semibold", E(20), GraphicsUnit.Pixel); fSemibold = new("Segoe UI Semibold", E(14), GraphicsUnit.Pixel);
            Font = fNormal;
            foreach (var a in tabs) { a.MouseButton.Font = fNormal; a.MouseButton.Semibold = fSemibold; foreach (var c in a.Cards) { c.Font = fNormal; c.Small = fSmall; if (c.ControlOf != null) c.ControlOf.Font = fNormal; if (c.ControlOf is FieldWin t) t.Box.Font = fNormal; } }
            foreach (var (c, n) in fields) { c.Font = c.Box.Font = n.Font = fNormal; }
            foreach (var c in new Control[] { remember, forget, display, update, connect, notice }) c.Font = fNormal;
            toEveryone.Font = fSmall;
            foreach (var f in stale) f.Dispose();
        }
        int wideOne = E(560), m = E(28), util = wideOne - 2 * m, x = E(16);
        foreach (var a in tabs) { a.MouseButton.Visible = openFile; a.MouseButton.SetBounds(x, E(72), a.MouseButton.Ideal, E(38)); x = a.MouseButton.Right + E(4); }

        logon.Smooth = !openFile; logon.PaintAll();
        int d = openFile ? E(16) : 0, y = d;
        foreach (var (c, n) in fields)
        {
            n.SetBounds(d, y, util - 2 * d, E(22)); c.SetBounds(d, y + E(26), util - 2 * d, E(34)); c.PerformLayout(); y += E(72);
        }
        remember.SetBounds(d, y - E(2), remember.Ideal, E(28));
        forget.Visible = openFile; forget.SetBounds(util - d - forget.Ideal, y - E(3), forget.Ideal, E(30)); y += E(26) + d;
        logon.SetBounds(0, 0, util, y);

        int largest = 0, atTop = openFile ? E(118) : E(72);
        foreach (var a in tabs)
        {
            int cy = 0;
            foreach (var c in a.Cards)
            {
                if (c != logon)
                {
                    c.Visible = openFile;
                    if (!openFile) continue;
                    c.SetBounds(0, cy, util, E(70));
                    int l = c.ControlOf is ListWin or FieldWin ? E(230) : c.ControlOf is ButtonWin b ? b.Ideal : E(150);
                    c.ControlOf!.SetBounds(util - E(16) - l, E(18), l, E(34)); c.ControlOf.PerformLayout();
                }
                cy = c.Bottom + E(8);
            }
            if (a.Page == toEveryone.Parent) toEveryone.SetBounds(0, cy, util, E(20));
            largest = Math.Max(largest, cy - E(8));
        }
        foreach (var a in tabs) a.Page.SetBounds(m, atTop, util, largest); // all as tall as the tallest: the window does not change when switching tabs
        y = atTop + largest + E(16);
        if (notice.Text != "") { notice.SetBounds(m, y, util, notice.FullHeight(util)); y = notice.Bottom + E(16); }
        notice.Visible = notice.Text != "";

        footer.SetBounds(0, y, wideOne, E(67));
        int lc = Math.Max(E(130), connect.Ideal);
        connect.SetBounds(wideOne - m - lc, E(17), lc, E(34));
        display.SetBounds(E(16), E(17), display.Ideal, E(34));
        update.SetBounds(connect.Left - E(8) - update.Ideal, E(17), update.Ideal, E(34));
        ClientSize = new Size(wideOne, footer.Bottom);
        ResumeLayout(true);
        Invalidate(true);
    }

    protected override void OnPaint(PaintEventArgs e)
    {
        base.OnPaint(e);
        var g = e.Graphics; int l = this.E(40), x = this.E(82);
        g.InterpolationMode = System.Drawing.Drawing2D.InterpolationMode.HighQualityBicubic; g.PixelOffsetMode = System.Drawing.Drawing2D.PixelOffsetMode.HighQuality;
        g.DrawImage(icon, this.E(28), this.E(14), l, l);
        TextRenderer.DrawText(g, "Command Remote Desktop", fTitle, new Rectangle(x, this.E(10), Width - x, this.E(28)), Theme.TextColor, Painter.OneLine);
        TextRenderer.DrawText(g, T("Connect to your Mac"), fNormal, new Rectangle(x, this.E(37), Width - x, this.E(20)), Theme.Muted, Painter.OneLine);
    }
    protected override void Dispose(bool d)
    {
        if (d) { Theme.Changed -= PaintAll; cleanup.Dispose(); icon.Dispose(); }
        base.Dispose(d);
    }

    string loaded = "";

    /// By address or, if none matches, by name.
    SavedMac? Find(string e)
    {
        e = e.Trim();
        SavedMac? Put(Func<SavedMac, string> o) => e == "" ? null : cfg.Macs.FirstOrDefault(m => o(m).Equals(e, StringComparison.OrdinalIgnoreCase));
        return Put(m => m.Address) ?? Put(m => m.InList()) ?? Put(m => m.Name);
    }
    /// Leaves the field as "address (name)" and returns only the address. Edited by hand? If it is a stored Mac, load its data; if new, do not keep the other's name.
    string VerifyAddress()
    {
        var e = address.Text.Trim();
        int i = e.IndexOf(" (");
        var so = i > 0 ? e[..i].Trim() : e;
        if ((Find(e) ?? Find(so)) is { } m)
        {
            if (m.Address != loaded) LoadFields(m.Address); else address.Text = m.InList();
            return m.Address;
        }
        address.Text = so;
        if (alias.Text.Trim() == (Find(loaded)?.Name ?? "")) alias.Text = "";
        return so;
    }
    /// The name of a stored Mac applies at once, without connecting.
    void SaveName()
    {
        var target = VerifyAddress();
        cfg = Config.Read();
        var n = alias.Text.Trim();
        if (Find(target) is not { } m || m.Name == n) return;
        m.Name = n;
        cfg.Save();
        ShowRecents();
        FillList();
        address.Text = m.InList();
    }
    void FocusField()
    {
        tabs[0].MouseButton.Checked = true;
        (address.Text == "" ? address.Box : user.Text == "" ? user.Box : password.Text == "" ? password.Box : (Control)connect).Focus();
    }
    /// In a corner of the footer, without interrupting anyone.
    async Task CheckVersion()
    {
        var v = await UpdateCheck.Lookup(ProtocolVersion.Version, DateTime.UtcNow, UpdateCheck.AskGitHub);
        if (IsDisposed) return;
        update.Text = v == null ? "" : T("Version {0} is available", v);
        update.Visible = v != null;
        Arrange();
    }
    void Notify(string t) { notice.Text = t; Arrange(); }
    void ShowOptions(bool yes)
    {
        openFile = yes;
        tabs[0].MouseButton.Checked = true;
        foreach (var a in tabs) a.Page.Visible = a.MouseButton.Checked;
        display.ArrowOf = yes ? "\uE70E" : "\uE70D"; display.Text = yes ? T("Hide options") : T("Show options");
        Arrange();
    }

    void FillList()
    {
        address.Choices = [.. cfg.Macs.Select(m => m.InList())];
        address.Box.AutoCompleteCustomSource.Clear(); address.Box.AutoCompleteCustomSource.AddRange([.. cfg.Macs.SelectMany(m => new[] { m.InList(), m.Name }).Where(t => t != "")]);
        address.PerformLayout(); address.Invalidate();
    }

    string monitor = "";
    void FillResolutions()
    {
        var t = IsHandleCreated ? Screen.FromControl(this) : Screen.FromPoint(MousePosition);
        if (t.DeviceName == monitor) return;
        monitor = t.DeviceName;
        var before = (window.SelectedItem as Choice<string>)?.Val;
        window.Items.Clear();
        window.Items.Add(new Choice<string>(T("Full screen ({0} × {1})", t.Bounds.Width, t.Bounds.Height), SavedMac.LikeMyScreen));
        foreach (var r in Monitor_.Resolutions(t.DeviceName)) window.Items.Add(new Choice<string>($"{r.Width} × {r.Height}", $"{r.Width}x{r.Height}"));
        window.Items.Add(new Choice<string>(T("Keep the one the Mac uses"), ""));
        if (before != null) ChooseResolution(before);
    }
    int WindowsScale => (int)Math.Round(DeviceDpi * 100 / 96.0);
    void LabelScale()
    {
        bool was = Equals(scale.SelectedItem, scale.Items[0]);
        scale.Items[0] = new Choice<int>(T("Same as Windows ({0}%)", WindowsScale), 0);
        if (was) scale.SelectedItem = scale.Items[0];
    }
    void ChooseScale(int v)
    {
        var o = scale.Items.Cast<Choice<int>>().FirstOrDefault(o => o.Val == v);
        scale.SelectedItem = o ?? scale.Items[0];
    }
    void ChooseResolution(string v)
    {
        var o = window.Items.Cast<Choice<string>>().FirstOrDefault(o => o.Val == v);
        if (o == null) window.Items.Insert(1, o = new Choice<string>(v.Replace("x", " × "), v)); // stored on another monitor
        window.SelectedItem = o;
    }

    void LoadFields(string e)
    {
        var m = Find(e) ?? new SavedMac();
        loaded = m.Address;
        address.Text = m.InList();
        alias.Text = m.Name;
        user.Text = m.User;
        password.Text = m.ReadPassword();
        remember.Checked = m.Password != "";
        fullScreen.Checked = m.FullScreen;
        sound.Checked = m.MacSound;
        copyItems.Checked = m.CopyItems;
        keys.SelectedItem = keys.Items.Cast<Choice<ShortcutTarget>>().FirstOrDefault(o => o.Val == m.Shortcuts) ?? keys.Items[0];
        lockOnExit.SelectedItem = lockOnExit.Items.Cast<Choice<int>>().FirstOrDefault(o => o.Val == (m.Lock ? m.Grace : -1)) ?? lockOnExit.Items[1];
        blackOut.Checked = m.BlackOutMonitor;
        ChooseResolution(m.Window);
        ChooseScale(m.Scale);
        quality.SelectedItem = quality.Items.Cast<Choice<int>>().FirstOrDefault(o => o.Val == m.MaxMbps) ?? quality.Items[0];
        forget.Enabled = m.Address != "";
        Notify("");
    }

    void ShowRecents()
    {
        var removedOnes = RecentMacs.Sync(cfg.Macs);
        if (removedOnes.Count == 0) return;
        cfg = Config.Read();
        foreach (var m in cfg.Macs.Where(m => removedOnes.Contains(m.Address, StringComparer.OrdinalIgnoreCase))) m.HiddenFromRecents = true;
        cfg.Save();
    }

    /// Rereads before saving: another window of the app may be open, connected to another Mac.
    void Persist(SavedMac m)
    {
        cfg = Config.Read();
        if (Find(m.Address) is { } oldOne) cfg.Macs.Remove(oldOne);
        cfg.Macs.Insert(0, m);
        cfg.Save();
        ShowRecents();
    }

    void Forget()
    {
        cfg = Config.Read();
        if (Find(VerifyAddress()) is not { } m) return;
        if (MessageBox.Show(this, T("Remove {0}? The saved address, password and options will be deleted.", m.InList()), Program.Name, MessageBoxButtons.YesNo, MessageBoxIcon.Warning, MessageBoxDefaultButton.Button2) != DialogResult.Yes) return;
        cfg = Config.Read(); // another window may have changed something while the question was open
        if (Find(m.Address) is not { } now) return;
        m = now;
        cfg.Macs.Remove(m); verified.Remove(m.Address);
        cfg.Save();
        Config.ForgetDamaged();
        ShowRecents();
        FillList();
        LoadFields(cfg.Macs.FirstOrDefault()?.Address ?? "");
        FocusField();
    }

    readonly Dictionary<string, string> verified = new(StringComparer.OrdinalIgnoreCase); // confirmed just now, but not signed in yet

    /// New Mac at this address: accept it if it is one already known by another; otherwise, ask.
    bool Verify(SavedMac m, string identity)
    {
        if (!cfg.Macs.Any(x => x.Identity == identity))
        {
            using var t = new CodeWindow(identity);
            if (t.ShowDialog(this) != DialogResult.OK) return false;
        }
        m.Identity = verified[m.Address] = identity;
        return true;
    }

    async Task Connect()
    {
        Notify("");
        var target = VerifyAddress(); // with Enter, the field never loses the focus
        if (target == "" || user.Text.Trim() == "" || password.Text == "") { Notify(T("Fill in computer, user name and password.")); FocusField(); return; }
        int moment = ((Choice<int>)lockOnExit.SelectedItem!).Val;
        var m = new SavedMac
        {
            Address = target, Identity = Find(target)?.Identity is { Length: > 0 } i ? i : verified.GetValueOrDefault(target, ""), Name = alias.Text.Trim(), User = user.Text.Trim(), FullScreen = fullScreen.Checked, MacSound = sound.Checked, CopyItems = copyItems.Checked, Shortcuts = ((Choice<ShortcutTarget>)keys.SelectedItem!).Val, Lock = moment >= 0, Grace = moment >= 0 ? moment : 60, BlackOutMonitor = blackOut.Checked,
            Window = ((Choice<string>)window.SelectedItem!).Val, Scale = ((Choice<int>)scale.SelectedItem!).Val, MaxMbps = ((Choice<int>)quality.SelectedItem!).Val,
        };
        // A second connection would drop the one already open in another window.
        if (RecentMacs.BringForward(m.Address) || m.Identity != "" && RecentMacs.BringForward(m.Identity)) { Notify(T("This Mac is already open in another window.")); return; }
        m.SavePassword(remember.Checked ? password.Text : "");
        connect.Enabled = false; connect.Text = T("Connecting...");
        var c = new Connection();
        var key = password.Text;
        var b = Screen.FromControl(this).Bounds;
        var screen = m.Window == SavedMac.LikeMyScreen ? $"{b.Width}x{b.Height}" : m.Window;
        var requestedSize = Size.Empty; double factor = 1;
        if (screen.Split('x') is [var pl, var pa] && int.TryParse(pl, out var width) && int.TryParse(pa, out var height))
        {
            (requestedSize, var retina, factor) = SavedMac.ScaledSize(new Size(width, height), m.Scale > 0 ? m.Scale : WindowsScale);
            screen = $"{requestedSize.Width}x{requestedSize.Height}" + (retina ? "@2" : "");
        }
        Task<string> SignIn(Connection x) => x.SignIn(m.Identity, m.Address, m.User, key, m.MaxMbps, m.MacSound, screen, m.Lock, m.BlackOutMonitor, m.CopyItems, m.Grace);
        async Task<Connection> Reconnect()
        {
            var n = new Connection();
            try { await SignIn(n); return n; } catch { n.Dispose(); throw; }
        }
        try
        {
            string memo;
            try { memo = await SignIn(c); }
            catch (NewMac n)
            {
                c.Dispose();
                if (RecentMacs.BringForward(n.Identity)) { Notify(T("This Mac is already open in another window.")); return; } // new address of a Mac already open
                if (!Verify(m, n.Identity)) return;
                c = new Connection();
                memo = await SignIn(c);
            }
            Persist(m);
            FillList();
            LoadFields(m.Address);
            var s = new SessionWindow(c, m.Caption(), null, m, Reconnect, () => { m.Name = Config.Read().Macs.FirstOrDefault(x => x.Address.Equals(m.Address, StringComparison.OrdinalIgnoreCase))?.Name ?? m.Name; Persist(m); }, requestedSize, factor); // the name may have changed in another window
            s.FormClosed += (_, _) => { LoadFields(m.Address); Show(); Activate(); Notify(s.Reason); };
            Hide();
            s.Show();
            if (memo != "") MessageBox.Show(s, memo, Program.Name, MessageBoxButtons.OK, MessageBoxIcon.Information);
        }
        catch (Exception e) { c.Dispose(); Notify(e.Message); }
        finally { connect.Enabled = true; connect.Text = T("Connect"); }
    }
}
