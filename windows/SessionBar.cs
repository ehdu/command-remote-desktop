using System.Runtime.InteropServices;

namespace CommandRemoteDesktop;

/// The full screen bar, like the one in Windows 11 Remote Desktop (same sizes, colour and icons): pin and signal on the left, name in the middle, window buttons on the right.
sealed class SessionBar : Form
{
    static readonly Color Backdrop = Color.FromArgb(32, 32, 32), Lit = Color.FromArgb(56, 56, 56), RedTint = Color.FromArgb(196, 43, 28);
    static readonly string IconFont = FontFamily.Families.Any(f => f.Name == "Segoe Fluent Icons") ? "Segoe Fluent Icons" : "Segoe MDL2 Assets";
    readonly string name;
    readonly (string Hint, Action Action)[] buttons; // pin, signal, minimize, restore, close
    readonly ContextMenuStrip menu = MenuWin.Fresh();
    readonly ToolTip hint = new();
    int about = -1, signal = 4, shifted;
    Point? dragging;

    public bool Pinned { get; private set; }
    public bool MenuOpen => menu.Visible;
    /// From 0 to 4 bars, depending on the network delay.
    public void ShowSignal(int n)
    {
        if (signal == n) return;
        signal = n;
        if (about == 1) hint.SetToolTip(this, Hint(1));
        Invalidate();
    }
    string Hint(int i) => i switch
    {
        0 when Pinned => T("Unpin the bar"),
        1 => T(signal switch { 4 => "Good connection", 3 => "Fair connection", 0 => "No response from the Mac", _ => "Weak connection" }) + "\n" + buttons[1].Hint,
        _ => buttons[i].Hint,
    };

    public SessionBar(string name, Action minimize, Action undo, Action shut, Func<int> quality, Action<int> changeQuality)
    {
        this.name = name;
        FormBorderStyle = FormBorderStyle.None;
        ShowInTaskbar = false;
        StartPosition = FormStartPosition.Manual;
        AutoScaleMode = AutoScaleMode.None;
        BackColor = Backdrop;
        DoubleBuffered = true;
        foreach (var (caption, mbps) in SavedMac.Qualities) menu.Items.Add(T(caption), null, (_, _) => changeQuality(mbps)).Tag = mbps;
        menu.Opening += (_, _) => { foreach (ToolStripMenuItem i in menu.Items) i.Checked = (int)i.Tag! == quality(); };
        buttons =
        [
            (T("Pin the bar"), () => Pinned = !Pinned),
            (T("Video quality"), () => menu.Show(this, new Point(Area(1).Left, Height))),
            (T("Minimize"), () => { Hide(); minimize(); }),
            (T("Exit full screen"), () => { Hide(); undo(); }),
            (T("Disconnect"), () => { Hide(); shut(); }),
        ];
    }

    int E(double v) => (int)Math.Round(v * DeviceDpi / 96);

    /// Places it at the top of the given screen and shows it.
    public void Appear(Form owner, Rectangle screen)
    {
        _ = Handle;
        using var f = new Font("Segoe UI", E(15), GraphicsUnit.Pixel);
        int l = Math.Min(Math.Max(E(449), TextRenderer.MeasureText(name, f).Width + 2 * E(160)), screen.Width - E(40)), a = E(32);
        shifted = Math.Clamp(shifted, -(screen.Width - l) / 2, (screen.Width - l) / 2);
        Bounds = new Rectangle(screen.Left + (screen.Width - l) / 2 + shifted, screen.Top, l, a);
        Show(owner);
    }

    Rectangle Area(int i)
    {
        int b = E(48), m = E(8);
        return i < 2 ? new Rectangle(m + i * b, 0, b, Height) : new Rectangle(Width - m - (5 - i) * b, 0, b, Height);
    }
    int On(Point p) { for (int i = 0; i < 5; i++) if (Area(i).Contains(p)) return i; return -1; }

    protected override void OnPaint(PaintEventArgs e)
    {
        var g = e.Graphics;
        g.TextRenderingHint = System.Drawing.Text.TextRenderingHint.ClearTypeGridFit;
        if (about >= 0) { using var f = new SolidBrush(about == 4 ? RedTint : Lit); g.FillRectangle(f, Area(about)); }
        void AppIcon(int i, string s, int px, FontStyle painter = FontStyle.Bold)
        {
            using var f = new Font(IconFont, E(px), painter, GraphicsUnit.Pixel);
            TextRenderer.DrawText(g, s, f, Area(i), Color.White, TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.NoPadding);
        }
        AppIcon(0, Pinned ? "\uE77A" : "\uE718", 18); AppIcon(3, "\uE923", 14, FontStyle.Regular); AppIcon(4, "\uE8BB", 12);

        var s = Area(1);
        int wide = E(4), gap = E(2), pe = s.Top + (s.Height + E(18)) / 2, x = s.Left + (s.Width - 4 * wide - 3 * gap) / 2;
        using var full = new SolidBrush(Color.White);
        g.FillRectangle(full, Area(2).Left + (Area(2).Width - E(12)) / 2, Height / 2 - E(1), E(12), Math.Max(1, E(1.3)));
        using var blank = new SolidBrush(Color.FromArgb(90, 255, 255, 255));
        for (int i = 0; i < 4; i++) { int h = E(8 + i * 3); g.FillRectangle(i < signal ? full : blank, x + i * (wide + gap), pe - h, wide, h); }

        using var letter = new Font("Segoe UI", E(15), GraphicsUnit.Pixel);
        var midpoint = new Rectangle(Area(2).Width * 3 + E(8), 0, Width - 2 * (Area(2).Width * 3 + E(8)), Height);
        TextRenderer.DrawText(g, name, letter, midpoint, Color.White, TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.EndEllipsis);
    }

    protected override void OnMouseDown(MouseEventArgs e)
    {
        base.OnMouseDown(e);
        if (e.Button == MouseButtons.Left && On(e.Location) < 0) dragging = new Point(MousePosition.X - Left, Left - shifted);
    }

    protected override void OnMouseMove(MouseEventArgs e)
    {
        base.OnMouseMove(e);
        if (dragging is { } a)
        {
            var t = Screen.FromControl(this).Bounds;
            Left = Math.Clamp(MousePosition.X - a.X, t.Left, t.Right - Width);
            shifted = Left - a.Y;
            return;
        }
        int i = On(e.Location);
        if (i == about) return;
        about = i;
        hint.SetToolTip(this, i < 0 ? null : Hint(i));
        Invalidate();
    }

    protected override void OnMouseUp(MouseEventArgs e)
    {
        base.OnMouseUp(e);
        bool dragged = dragging != null;
        dragging = null;
        int i = On(e.Location);
        if (dragged || e.Button != MouseButtons.Left || i < 0) return;
        buttons[i].Action();
        if (!IsDisposed) Invalidate();
    }

    protected override void OnMouseLeave(EventArgs e) { base.OnMouseLeave(e); about = -1; Invalidate(); }
    protected override void Dispose(bool d) { if (d) { menu.Dispose(); hint.Dispose(); } base.Dispose(d); }

    protected override void OnHandleCreated(EventArgs e)
    {
        base.OnHandleCreated(e);
        int yes = 1, rounded = 2; // rounded corners and outline by Windows 11 itself, as in the Remote Desktop bar
        DwmSetWindowAttribute(Handle, 20, ref yes, 4);
        DwmSetWindowAttribute(Handle, 33, ref rounded, 4);
    }
    [DllImport("dwmapi.dll")] static extern int DwmSetWindowAttribute(IntPtr h, int which, ref int val, int size);

    protected override bool ShowWithoutActivation => true;
    protected override CreateParams CreateParams { get { var c = base.CreateParams; c.ExStyle |= 0x08000000; return c; } } // WS_EX_NOACTIVATE
}

/// Resolutions the monitor accepts (macOS does not accept less than 1024x720).
static class Monitor_
{
    public static List<Size> Resolutions(string device)
    {
        var l = new HashSet<Size>();
        var m = new Mode { size = (ushort)Marshal.SizeOf<Mode>() };
        for (int i = 0; EnumDisplaySettings(device, i, ref m); i++) if (m.width >= 1024 && m.height >= 720 && m.width <= 5120 && m.height <= 2880) l.Add(new Size(m.width, m.height));
        return [.. l.OrderByDescending(s => s.Width).ThenByDescending(s => s.Height)];
    }

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    struct Mode
    {
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string name;
        public ushort version, driverVersion, size, extra; public uint fields;
        public int x, y, orientation, pinned;
        public short color, duplex, resY, ttOption, joinedText;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string form;
        public ushort dpi; public int bits, width, height, flagsIn, hz, a, b, c, d, e, f, g, h;
    }
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern bool EnumDisplaySettings(string device, int i, ref Mode m);
}
