namespace CommandRemoteDesktop;

/// First connection to a Mac: the person checks that whoever answered is really it, before the password leaves here.
sealed class CodeWindow : Form
{
    readonly Label title = new() { Text = T("Is this really your Mac?") }, text = new() { Text = T("On the Mac's screen, click the Command Remote Desktop icon in the menu bar at the top. The code must match this one:") };
    readonly Label code = new() { TextAlign = ContentAlignment.MiddleCenter }, rating = new() { Text = T("If it is different, cancel. Your password has not been sent yet.") };
    readonly ButtonWin yes = new() { Text = T("It matches, connect"), ButtonLook = ButtonLook.Primary, DialogResult = DialogResult.OK }, deny = new() { Text = T("Cancel"), DialogResult = DialogResult.Cancel };

    public CodeWindow(string identity)
    {
        Text = Program.Name; Icon = Program.AppIcon;
        code.Text = Code(identity); code.AccessibleName = T("Mac's code") + " " + code.Text;
        AutoScaleMode = AutoScaleMode.None; FormBorderStyle = FormBorderStyle.FixedDialog; MaximizeBox = MinimizeBox = ShowInTaskbar = false;
        StartPosition = FormStartPosition.CenterParent;
        Controls.AddRange([title, text, code, rating, deny, yes]);
        CancelButton = deny; ActiveControl = deny; // Enter without reading must not accept
        BackColor = Theme.Backdrop; ForeColor = Theme.TextColor; code.BackColor = Theme.Footer; rating.ForeColor = Theme.Muted;
    }
    protected override void OnHandleCreated(EventArgs e) { base.OnHandleCreated(e); Theme.Window(this, true); }
    protected override void OnLoad(EventArgs e) { Arrange(); base.OnLoad(e); }
    protected override void OnDpiChanged(DpiChangedEventArgs e) { base.OnDpiChanged(e); Arrange(); }

    void Arrange()
    {
        int E(float v) => Painter.E(this, v);
        int m = E(28), l = E(440), y = E(22);
        Font = new("Segoe UI", E(14), GraphicsUnit.Pixel);
        title.Font = new("Segoe UI Semibold", E(20), GraphicsUnit.Pixel); code.Font = new("Consolas", E(25), FontStyle.Bold, GraphicsUnit.Pixel);
        void Put(Label r, int after) { int a = TextRenderer.MeasureText(r.Text, r.Font, new Size(l, 0), TextFormatFlags.WordBreak).Height; r.SetBounds(m, y, l, a + E(2)); y += a + E(after); }
        Put(title, 12); Put(text, 16);
        code.SetBounds(m, y, l, E(64)); y += E(64 + 16);
        Put(rating, 24);
        int ls = Math.Max(E(130), yes.Ideal), ln = Math.Max(E(110), deny.Ideal);
        yes.SetBounds(m + l - ls, y, ls, E(34)); deny.SetBounds(m + l - ls - E(8) - ln, y, ln, E(34));
        ClientSize = new Size(l + 2 * m, y + E(34 + 22));
    }

    /// The first 80 bits, the same way the Mac shows them (Identity.swift). Without 0, 1, I and O, which are easy to confuse.
    public static string Code(string identity)
    {
        const string letters = "23456789ABCDEFGHJKLMNPQRSTUVWXYZ";
        var h = Convert.FromHexString(identity);
        var s = new System.Text.StringBuilder();
        for (int i = 0; i < 16; i++)
        {
            int bit = i * 5, v = (h[bit / 8] << 8 | h[bit / 8 + 1]) >> (11 - bit % 8) & 31;
            if (i > 0 && i % 4 == 0) s.Append('-');
            s.Append(letters[v]);
        }
        return s.ToString();
    }
}
