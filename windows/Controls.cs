using System.Drawing.Drawing2D;
using System.Runtime.InteropServices;
using Microsoft.Win32;

namespace CommandRemoteDesktop;

enum ThemeMode { Windows, Light, Dark }

/// Windows 11 colours, light and dark.
static class Theme
{
    static ThemeMode mode;
    public static bool Dark { get; private set; } = FromWindows();
    public static event Action? Changed;
    public static ThemeMode Mode { get => mode; set { mode = value; Reload(); } }

    /// The user changed the theme in Windows, or here in the app.
    public static void Reload()
    {
        bool created = mode == ThemeMode.Windows ? FromWindows() : mode == ThemeMode.Dark;
        if (created == Dark) return;
        Dark = created; Changed?.Invoke();
    }
    static bool FromWindows()
    {
        try { return Registry.GetValue(@"HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize", "AppsUseLightTheme", 1) is 0; }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException or System.Security.SecurityException) { return false; }
    }

    static Color C(int light, int dark) { int v = Dark ? dark : light; return Color.FromArgb(v >> 16 & 255, v >> 8 & 255, v & 255); }
    public static Color Backdrop => C(0xF3F3F3, 0x202020);
    public static Color Footer => C(0xE9E9E9, 0x1A1A1A);
    public static Color Card => C(0xFDFDFD, 0x2B2B2B);
    public static Color Line => C(0xE3E3E3, 0x3A3A3A);
    public static Color TextColor => C(0x1B1B1B, 0xFFFFFF);
    public static Color Muted => C(0x5A5A5A, 0xC5C5C5);
    public static Color BlackedOut => C(0xA0A0A0, 0x787878);
    public static Color Field => C(0xFFFFFF, 0x2D2D2D);
    public static Color FieldBorder => C(0xD6D6D6, 0x404040);
    public static Color FieldBase => C(0x868686, 0x9A9A9A);
    public static Color AccentTint => C(0x005FB8, 0x4CC2FF);
    public static Color AccentHover => C(0x1A6FC0, 0x47B1E8);
    public static Color AccentPressed => C(0x3480C8, 0x3E9BCC);
    public static Color OnAccent => C(0xFFFFFF, 0x000000);
    public static Color MouseButton => C(0xFDFDFD, 0x323232);
    public static Color ButtonHover => C(0xF0F0F0, 0x3A3A3A);
    public static Color ButtonPressed => C(0xE6E6E6, 0x272727);
    public static Color ButtonBorder => C(0xD2D2D2, 0x464646);
    public static Color Hover => C(0xE6E6E6, 0x333333);
    public static Color ErrorTint => C(0xF9F9F9, 0x202020);
    public static Color ErrorTintBorder => C(0xD9D9D9, 0x3C3C3C);
    public static Color Track => C(0xD9D9D9, 0x454545);
    public static Color Danger => C(0xFDE7E9, 0x442726);
    public static Color DangerBorder => C(0xF1C6CA, 0x5C3533);

    /// Title bar in the theme; with a colour, it blends into the rest of the window (Windows 11).
    public static void Window(Form f, bool merge)
    {
        int dark = Dark ? 1 : 0;
        DwmSetWindowAttribute(f.Handle, 20, ref dark, 4);
        if (!merge) return;
        int backdrop = ColorTranslator.ToWin32(Backdrop), text = ColorTranslator.ToWin32(TextColor);
        DwmSetWindowAttribute(f.Handle, 35, ref backdrop, 4); DwmSetWindowAttribute(f.Handle, 36, ref text, 4);
    }
    [DllImport("dwmapi.dll")] static extern int DwmSetWindowAttribute(IntPtr h, int a, ref int v, int t);
}

/// Drawing shared by the controls.
static class Painter
{
    public static readonly string Glyphs = FontFamily.Families.Any(f => f.Name == "Segoe Fluent Icons") ? "Segoe Fluent Icons" : "Segoe MDL2 Assets";
    public const TextFormatFlags OneLine = TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine | TextFormatFlags.NoPrefix | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPadding;
    public const TextFormatFlags Center2 = OneLine | TextFormatFlags.HorizontalCenter;

    /// Sizes at the text size of the monitor the window is on.
    public static int E(this Control c, float v) => (int)Math.Round(v * (c.FindForm() ?? c).DeviceDpi / 96f);

    public static GraphicsPath Rounded(RectangleF r, float radius)
    {
        var p = new GraphicsPath(); float d = Math.Max(1, radius * 2);
        p.AddArc(r.X, r.Y, d, d, 180, 90); p.AddArc(r.Right - d, r.Y, d, d, 270, 90);
        p.AddArc(r.Right - d, r.Bottom - d, d, d, 0, 90); p.AddArc(r.X, r.Bottom - d, d, d, 90, 90);
        p.CloseFigure(); return p;
    }
    public static void Box(Graphics g, RectangleF r, float radius, Color inside, Color? border = null, float thick = 1)
    {
        g.SmoothingMode = SmoothingMode.AntiAlias;
        r.Inflate(-thick / 2, -thick / 2);
        using var p = Rounded(r, radius);
        if (inside.A > 0) { using var b = new SolidBrush(inside); g.FillPath(b, p); }
        if (border is { } c) { using var l = new Pen(c, thick); g.DrawPath(l, p); }
    }
    public static void FocusTint(Control c, Graphics g, bool display) { if (display) Box(g, new RectangleF(0, 0, c.Width, c.Height), c.E(4), Color.Transparent, Theme.TextColor, c.E(2)); }
    public static void AppIcon(Control c, Graphics g, string s, Rectangle r, float px, Color color)
    {
        using var f = new Font(Glyphs, c.E(px), GraphicsUnit.Pixel);
        TextRenderer.DrawText(g, s, f, r, color, Center2);
    }
    public static int FullWidth(string t, Font f) => TextRenderer.MeasureText(t, f, Size.Empty, TextFormatFlags.NoPrefix | TextFormatFlags.SingleLine | TextFormatFlags.NoPadding).Width;
}

enum ButtonLook { Primary, Regular, Subtle }

sealed class ButtonWin : Button
{
    public ButtonLook ButtonLook = ButtonLook.Regular;
    public string ArrowOf = ""; // drawing before the text
    public int Drawings = 10; // its size
    bool about, pressing;
    public ButtonWin() => SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer, true);
    public int Ideal => Painter.FullWidth(Text, Font) + this.E(ArrowOf != "" ? 34 + Drawings : 34);
    protected override void OnMouseEnter(EventArgs e) { about = true; Invalidate(); base.OnMouseEnter(e); }
    protected override void OnMouseLeave(EventArgs e) { about = pressing = false; Invalidate(); base.OnMouseLeave(e); }
    protected override void OnMouseDown(MouseEventArgs e) { pressing = true; Invalidate(); base.OnMouseDown(e); }
    protected override void OnMouseUp(MouseEventArgs e) { pressing = false; Invalidate(); base.OnMouseUp(e); }
    protected override void OnPaint(PaintEventArgs e)
    {
        var g = e.Graphics; g.Clear(Parent!.BackColor);
        var r = new RectangleF(0, 0, Width, Height);
        var text = Enabled ? Theme.TextColor : Theme.BlackedOut;
        if (ButtonLook == ButtonLook.Primary)
        {
            Painter.Box(g, r, this.E(4), !Enabled ? Theme.Track : pressing ? Theme.AccentPressed : about ? Theme.AccentHover : Theme.AccentTint);
            text = Enabled ? Theme.OnAccent : Theme.Muted;
        }
        else if (ButtonLook == ButtonLook.Regular) Painter.Box(g, r, this.E(4), pressing ? Theme.ButtonPressed : about ? Theme.ButtonHover : Theme.MouseButton, Theme.ButtonBorder);
        else if (about) Painter.Box(g, r, this.E(4), Theme.Hover);
        if (ArrowOf == "") TextRenderer.DrawText(g, Text, Font, ClientRectangle, text, Painter.Center2);
        else
        {
            Painter.AppIcon(this, g, ArrowOf, new Rectangle(this.E(12), 0, this.E(Drawings + 2), Height), Drawings, text);
            TextRenderer.DrawText(g, Text, Font, new Rectangle(this.E(22 + Drawings), 0, Width - this.E(22 + Drawings), Height), text, Painter.OneLine);
        }
        Painter.FocusTint(this, g, Focused && ShowFocusCues);
    }
}

/// Tab: when chosen, gets the accent line underneath. As it is a RadioButton, the arrow keys switch tabs.
sealed class TabWin : RadioButton
{
    bool about;
    public Font Semibold = DefaultFont;
    public TabWin() { SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer, true); AutoSize = false; AccessibleRole = AccessibleRole.PageTab; }
    public int Ideal => Painter.FullWidth(Text, Semibold) + this.E(26);
    protected override void OnMouseEnter(EventArgs e) { about = true; Invalidate(); base.OnMouseEnter(e); }
    protected override void OnMouseLeave(EventArgs e) { about = false; Invalidate(); base.OnMouseLeave(e); }
    protected override void OnPaint(PaintEventArgs e)
    {
        var g = e.Graphics; g.Clear(Parent!.BackColor);
        if (about) Painter.Box(g, new RectangleF(0, 0, Width, Height), this.E(4), Theme.Hover);
        TextRenderer.DrawText(g, Text, Checked ? Semibold : Font, new Rectangle(0, 0, Width, Height - this.E(3)), Checked ? Theme.TextColor : Theme.Muted, Painter.Center2);
        if (Checked) Painter.Box(g, new RectangleF(this.E(12), Height - this.E(6), Width - this.E(24), this.E(3)), this.E(1.5f), Theme.AccentTint);
        Painter.FocusTint(this, g, Focused && ShowFocusCues);
    }
}

/// On and off switch, with "On" beside it.
sealed class SwitchWin : CheckBox
{
    public SwitchWin() { SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer, true); AutoSize = false; Cursor = Cursors.Hand; }
    protected override void OnPaint(PaintEventArgs e)
    {
        var g = e.Graphics; g.Clear(Parent!.BackColor);
        int l = this.E(40), a = this.E(20), knob = this.E(12), m = this.E(4), x = Width - l - m, y = (Height - a) / 2;
        TextRenderer.DrawText(g, Checked ? T("On") : T("Off"), Font, new Rectangle(0, 0, x - this.E(10), Height), Enabled ? Theme.TextColor : Theme.BlackedOut, Painter.OneLine | TextFormatFlags.Right);
        var r = new RectangleF(x, y, l, a);
        if (Checked) Painter.Box(g, r, a / 2f, Enabled ? Theme.AccentTint : Theme.Track); else Painter.Box(g, r, a / 2f - .5f, Color.Transparent, Enabled ? Theme.FieldBase : Theme.Track);
        using (var b = new SolidBrush(!Enabled ? Theme.BlackedOut : Checked ? Theme.OnAccent : Theme.Muted)) g.FillEllipse(b, Checked ? x + l - knob - m : x + m, y + (a - knob) / 2f, knob, knob);
        Painter.FocusTint(this, g, Focused && ShowFocusCues);
    }
}

sealed class CheckWin : CheckBox
{
    public CheckWin() { SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer, true); AutoSize = false; }
    public int Ideal => Painter.FullWidth(Text, Font) + this.E(36);
    protected override void OnPaint(PaintEventArgs e)
    {
        var g = e.Graphics; g.Clear(Parent!.BackColor);
        int a = this.E(18), y = (Height - a) / 2;
        Painter.Box(g, new RectangleF(1, y, a, a), this.E(3), Checked ? Theme.AccentTint : Theme.Field, Checked ? null : Theme.FieldBase);
        if (Checked) Painter.AppIcon(this, g, "\uE73E", new Rectangle(1, y, a, a), 12, Theme.OnAccent);
        TextRenderer.DrawText(g, Text, Font, new Rectangle(a + this.E(10), 0, Width - a - this.E(10), Height), Theme.TextColor, Painter.OneLine);
        Painter.FocusTint(this, g, Focused && ShowFocusCues);
    }
}

/// Menu with the Windows 11 look, with the current item checked.
sealed class MenuWin : ToolStripProfessionalRenderer
{
    protected override void OnRenderToolStripBackground(ToolStripRenderEventArgs e) => e.Graphics.Clear(Theme.Card);
    protected override void OnRenderImageMargin(ToolStripRenderEventArgs e) { }
    protected override void OnRenderToolStripBorder(ToolStripRenderEventArgs e) { }
    protected override void OnRenderItemCheck(ToolStripItemImageRenderEventArgs e) { }
    protected override void OnRenderArrow(ToolStripArrowRenderEventArgs e) { e.ArrowColor = Theme.TextColor; base.OnRenderArrow(e); }
    protected override void OnRenderMenuItemBackground(ToolStripItemRenderEventArgs e)
    {
        var g = e.Graphics; var c = e.ToolStrip!; bool current = e.Item is ToolStripMenuItem { Checked: true };
        if (e.Item.Selected || current) Painter.Box(g, new RectangleF(c.E(4), 1, e.Item.Width - c.E(8), e.Item.Height - 2), c.E(4), e.Item.Selected ? Theme.Hover : Theme.Footer);
        if (current) Painter.Box(g, new RectangleF(c.E(4), e.Item.Height / 2f - c.E(8), c.E(3), c.E(16)), c.E(1.5f), Theme.AccentTint);
    }
    protected override void OnRenderItemText(ToolStripItemTextRenderEventArgs e) =>
        TextRenderer.DrawText(e.Graphics, e.Text, e.TextFont, new Rectangle(e.ToolStrip!.E(16), 0, e.Item.Width - e.ToolStrip!.E(20), e.Item.Height), Theme.TextColor, Painter.OneLine);

    public static ContextMenuStrip Fresh() { var m = new ContextMenuStrip { Renderer = new MenuWin(), ShowImageMargin = false, ShowCheckMargin = false }; m.HandleCreated += (_, _) => { int r = 2; DwmSetWindowAttribute(m.Handle, 33, ref r, 4); }; return m; }
    [DllImport("dwmapi.dll")] static extern int DwmSetWindowAttribute(IntPtr h, int a, ref int v, int t);
}

/// List that opens below a control, with the current item checked. Scrolls with the wheel; Enter chooses and Esc closes.
sealed class DropList : ToolStripDropDown
{
    readonly ListBox list = new() { BorderStyle = BorderStyle.None, DrawMode = DrawMode.OwnerDrawFixed, IntegralHeight = false };
    readonly object? current;
    readonly Action<object> choose;
    public DropList(Control owner, IEnumerable<object> items, object? current, Action<object> choose)
    {
        (this.current, this.choose) = (current, choose);
        int header = owner.E(34), m = owner.E(4);
        BackColor = list.BackColor = Theme.Card; Renderer = new MenuWin(); Padding = new Padding(1, m, 1, m); DropShadowEnabled = true;
        list.Font = owner.Font; list.ItemHeight = header; list.AccessibleName = owner.AccessibleName;
        list.Items.AddRange([.. items]);
        list.SelectedItem = current;
        list.DrawItem += Render;
        list.MouseMove += (_, e) => { int i = list.IndexFromPoint(e.Location); if (i >= 0 && i != list.SelectedIndex) list.SelectedIndex = i; };
        list.MouseClick += (_, e) => { if (list.IndexFromPoint(e.Location) >= 0) Choose(); };
        list.KeyDown += (_, e) => { if (e.KeyCode is Keys.Enter or Keys.Space) { e.Handled = true; Choose(); } };
        list.HandleCreated += (_, _) => SetWindowTheme(list.Handle, Theme.Dark ? "DarkMode_Explorer" : "Explorer", null);
        Items.Add(new ToolStripControlHost(list) { AutoSize = false, Margin = Padding.Empty, Padding = Padding.Empty, Size = new Size(owner.Width - 2, header * Math.Min(10, list.Items.Count)) });
        Opened += (_, _) => list.Focus();
        Closed += (_, _) => owner.BeginInvoke(Dispose);
        Show(owner, new Point(0, owner.Height + owner.E(2)));
    }
    void Choose() { if (list.SelectedItem is not { } o) return; Close(ToolStripDropDownCloseReason.ItemClicked); choose(o); }
    void Render(object? _, DrawItemEventArgs e)
    {
        if (e.Index < 0) return;
        var g = e.Graphics; var r = e.Bounds; var o = list.Items[e.Index]; bool thisOne = e.State.HasFlag(DrawItemState.Selected), marked = o.Equals(current);
        using (var b = new SolidBrush(Theme.Card)) g.FillRectangle(b, r);
        if (thisOne || marked) Painter.Box(g, new RectangleF(r.X + list.E(4), r.Y + 1, r.Width - list.E(8), r.Height - 2), list.E(4), thisOne ? Theme.Hover : Theme.Footer);
        if (marked) Painter.Box(g, new RectangleF(r.X + list.E(4), r.Y + r.Height / 2f - list.E(8), list.E(3), list.E(16)), list.E(1.5f), Theme.AccentTint);
        TextRenderer.DrawText(g, o.ToString(), list.Font, new Rectangle(r.X + list.E(16), r.Y, r.Width - list.E(20), r.Height), Theme.TextColor, Painter.OneLine);
    }
    protected override void OnHandleCreated(EventArgs e) { base.OnHandleCreated(e); int r = 2; DwmSetWindowAttribute(Handle, 33, ref r, 4); }
    [DllImport("dwmapi.dll")] static extern int DwmSetWindowAttribute(IntPtr h, int a, ref int v, int t);
    [DllImport("uxtheme.dll", CharSet = CharSet.Unicode)] static extern int SetWindowTheme(IntPtr h, string name, string? ids);
}

/// Choice among fixed options. Arrows change it; Space, F4 and Alt+Arrow open the list.
sealed class ListWin : Control
{
    public readonly List<object> Items = [];
    object? current;
    bool about;
    public event EventHandler? SelectedIndexChanged;
    [System.ComponentModel.DesignerSerializationVisibility(System.ComponentModel.DesignerSerializationVisibility.Hidden)]
    public object? SelectedItem
    {
        get => current;
        set { if (Equals(current, value)) return; current = value; Invalidate(); AccessibilityNotifyClients(AccessibleEvents.ValueChange, -1); SelectedIndexChanged?.Invoke(this, EventArgs.Empty); }
    }
    public ListWin()
    {
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.Selectable | ControlStyles.ResizeRedraw, true);
        TabStop = true; AccessibleRole = AccessibleRole.ComboBox;
    }
    void Open() { Focus(); _ = new DropList(this, Items, current, o => SelectedItem = o); }
    protected override AccessibleObject CreateAccessibilityInstance() => new AccessibleField(this);
    sealed class AccessibleField(ListWin l) : ControlAccessibleObject(l) { public override string? Value { get => l.current?.ToString(); set { } } }
    protected override void OnMouseEnter(EventArgs e) { about = true; Invalidate(); base.OnMouseEnter(e); }
    protected override void OnMouseLeave(EventArgs e) { about = false; Invalidate(); base.OnMouseLeave(e); }
    protected override void OnMouseDown(MouseEventArgs e) { base.OnMouseDown(e); if (e.Button == MouseButtons.Left) Open(); }
    protected override void OnGotFocus(EventArgs e) { base.OnGotFocus(e); Invalidate(); }
    protected override void OnLostFocus(EventArgs e) { base.OnLostFocus(e); Invalidate(); }
    protected override bool IsInputKey(Keys k) => k is Keys.Up or Keys.Down || base.IsInputKey(k);
    protected override void OnKeyDown(KeyEventArgs e)
    {
        base.OnKeyDown(e);
        if (e.KeyData is Keys.Space or Keys.F4 or (Keys.Alt | Keys.Down)) { Open(); e.Handled = true; }
        else if (e.KeyData is Keys.Up or Keys.Down && Items.Count > 0)
        {
            SelectedItem = Items[Math.Clamp(Items.IndexOf(current!) + (e.KeyData == Keys.Up ? -1 : 1), 0, Items.Count - 1)]; e.Handled = true;
        }
    }
    protected override void OnPaint(PaintEventArgs e)
    {
        var g = e.Graphics; g.Clear(Parent!.BackColor);
        Painter.Box(g, new RectangleF(0, 0, Width, Height), this.E(4), about ? Theme.ButtonHover : Theme.MouseButton, Theme.ButtonBorder);
        TextRenderer.DrawText(g, current?.ToString(), Font, new Rectangle(this.E(11), 0, Width - this.E(42), Height), Theme.TextColor, Painter.OneLine);
        Painter.AppIcon(this, g, "\uE70D", new Rectangle(Width - this.E(30), 0, this.E(20), Height), 10, Theme.TextColor);
        Painter.FocusTint(this, g, Focused && ShowFocusCues);
    }
}

/// Windows 11 text field. With options, it gets the arrow and the list.
sealed class FieldWin : Control
{
    public readonly TextBox Box = new() { BorderStyle = BorderStyle.None };
    public string[]? Choices;
    public event Action<string>? Chosen;
    public FieldWin()
    {
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
        TabStop = false; Cursor = Cursors.IBeam;
        Controls.Add(Box);
        Box.GotFocus += (_, _) => Invalidate(); Box.LostFocus += (_, _) => Invalidate();
        Box.KeyDown += (_, e) => { if (Choices is { Length: > 0 } && e.KeyCode is Keys.Down or Keys.F4) { Open(); e.Handled = true; } };
    }
#pragma warning disable CS8764, CS8765
    public override string Text { get => Box.Text; set => Box.Text = value; }
#pragma warning restore CS8764, CS8765
    public void PaintAll() { Box.BackColor = Theme.Field; Box.ForeColor = Theme.TextColor; Invalidate(); }
    bool HasArrow => Choices is { Length: > 0 };
    void Open() { if (HasArrow) _ = new DropList(this, Choices!, Text, o => { Chosen?.Invoke((string)o); Box.Focus(); Box.SelectAll(); }); }
    protected override void OnGotFocus(EventArgs e) { base.OnGotFocus(e); Box.Focus(); }
    protected override void OnMouseMove(MouseEventArgs e) { base.OnMouseMove(e); Cursor = HasArrow && e.X > Width - this.E(34) ? Cursors.Default : Cursors.IBeam; }
    protected override void OnMouseDown(MouseEventArgs e) { base.OnMouseDown(e); Box.Focus(); if (e.X > Width - this.E(34)) Open(); }
    protected override void OnLayout(LayoutEventArgs e)
    {
        base.OnLayout(e);
        Box.SetBounds(this.E(11), (Height - Box.PreferredHeight) / 2, Width - this.E(HasArrow ? 46 : 22), Box.PreferredHeight);
    }
    protected override void OnPaint(PaintEventArgs e)
    {
        var g = e.Graphics; g.Clear(Parent!.BackColor);
        Painter.Box(g, new RectangleF(0, 0, Width, Height), this.E(4), Theme.Field, Theme.FieldBorder);
        // The bottom line is stronger, and takes the accent colour while typing.
        int f = Box.Focused ? this.E(2) : 1;
        using (var p = Painter.Rounded(new RectangleF(0, 0, Width, Height), this.E(4)))
        using (var b = new SolidBrush(Box.Focused ? Theme.AccentTint : Theme.FieldBase)) { g.SetClip(new Rectangle(0, Height - f, Width, f)); g.FillPath(b, p); g.ResetClip(); }
        if (HasArrow) Painter.AppIcon(this, g, "\uE70D", new Rectangle(Width - this.E(30), 0, this.E(20), Height), 10, Theme.TextColor);
    }
}

/// Option card: icon, name, a sentence and the control on the right. Without a name, it only groups what is inside.
sealed class CardWin : Panel
{
    public bool Smooth; // no frame, in the window's colour
    readonly string icon, name, sentence;
    public readonly Control? ControlOf;
    public Font Small = DefaultFont;
    public CardWin(string icon = "", string name = "", string sentence = "", Control? control = null)
    {
        (this.icon, this.name, this.sentence, ControlOf) = (icon, name, sentence, control);
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
        if (control != null) { control.AccessibleName = name; control.AccessibleDescription = sentence; Controls.Add(control); }
    }
    public void PaintAll() { BackColor = Smooth ? Theme.Backdrop : Theme.Card; Invalidate(true); }
    protected override void OnPaintBackground(PaintEventArgs e) { }
    protected override void OnPaint(PaintEventArgs e)
    {
        var g = e.Graphics; g.Clear(Parent!.BackColor);
        if (!Smooth) Painter.Box(g, new RectangleF(0, 0, Width, Height), this.E(6), Theme.Card, Theme.Line);
        if (name == "") return;
        Painter.AppIcon(this, g, icon, new Rectangle(this.E(14), 0, this.E(24), Height), 18, Theme.TextColor);
        int x = this.E(52), l = (ControlOf?.Left ?? Width) - this.E(12) - x;
        const TextFormatFlags f = TextFormatFlags.WordBreak | TextFormatFlags.NoPadding | TextFormatFlags.NoPrefix | TextFormatFlags.EndEllipsis;
        int a1 = TextRenderer.MeasureText(g, name, Font, new Size(l, 0), f).Height, a2 = TextRenderer.MeasureText(g, sentence, Small, new Size(l, 0), f).Height, y = (Height - a1 - a2) / 2;
        TextRenderer.DrawText(g, name, Font, new Rectangle(x, y, l, a1), Theme.TextColor, f);
        TextRenderer.DrawText(g, sentence, Small, new Rectangle(x, y + a1, l, a2), Theme.Muted, f);
    }
}

/// Error notice above the footer.
sealed class NoticeWin : Control
{
    public NoticeWin() { SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true); TabStop = false; AccessibleRole = AccessibleRole.Alert; }
    const TextFormatFlags f = TextFormatFlags.WordBreak | TextFormatFlags.NoPadding | TextFormatFlags.NoPrefix;
    public int FullHeight(int l) => TextRenderer.MeasureText(Text, Font, new Size(l - this.E(56), 0), f).Height + this.E(24);
    protected override void OnPaint(PaintEventArgs e)
    {
        var g = e.Graphics; g.Clear(Parent!.BackColor);
        Painter.Box(g, new RectangleF(0, 0, Width, Height), this.E(6), Theme.Danger, Theme.DangerBorder);
        Painter.AppIcon(this, g, "\uE783", new Rectangle(this.E(12), this.E(12), this.E(20), this.E(20)), 16, Theme.Dark ? Color.FromArgb(255, 153, 164) : Color.FromArgb(196, 43, 28));
        TextRenderer.DrawText(g, Text, Font, new Rectangle(this.E(44), this.E(12), Width - this.E(56), Height - this.E(24)), Theme.TextColor, f);
    }
}
