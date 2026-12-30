using System.Drawing.Drawing2D;
using System.Runtime.InteropServices;
using Microsoft.Win32;

namespace CommandRemoteDesktop;

enum ModoTema { Windows, Claro, Escuro }

/// Cores do Windows 11, no claro e no escuro.
static class Tema
{
    static ModoTema modo;
    public static bool Escuro { get; private set; } = DoWindows();
    public static event Action? Mudou;
    public static ModoTema Modo { get => modo; set { modo = value; Reler(); } }

    /// O usuario trocou o tema no Windows, ou aqui no app.
    public static void Reler()
    {
        bool novo = modo == ModoTema.Windows ? DoWindows() : modo == ModoTema.Escuro;
        if (novo == Escuro) return;
        Escuro = novo; Mudou?.Invoke();
    }
    static bool DoWindows()
    {
        try { return Registry.GetValue(@"HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize", "AppsUseLightTheme", 1) is 0; }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException or System.Security.SecurityException) { return false; }
    }

    static Color C(int claro, int escuro) { int v = Escuro ? escuro : claro; return Color.FromArgb(v >> 16 & 255, v >> 8 & 255, v & 255); }
    public static Color Fundo => C(0xF3F3F3, 0x202020);
    public static Color Rodape => C(0xE9E9E9, 0x1A1A1A);
    public static Color Cartao => C(0xFDFDFD, 0x2B2B2B);
    public static Color Linha => C(0xE3E3E3, 0x3A3A3A);
    public static Color Texto => C(0x1B1B1B, 0xFFFFFF);
    public static Color Fraco => C(0x5A5A5A, 0xC5C5C5);
    public static Color Apagado => C(0xA0A0A0, 0x787878);
    public static Color Campo => C(0xFFFFFF, 0x2D2D2D);
    public static Color CampoBorda => C(0xD6D6D6, 0x404040);
    public static Color CampoBase => C(0x868686, 0x9A9A9A);
    public static Color Destaque => C(0x005FB8, 0x4CC2FF);
    public static Color DestaqueSobre => C(0x1A6FC0, 0x47B1E8);
    public static Color DestaqueAperta => C(0x3480C8, 0x3E9BCC);
    public static Color NoDestaque => C(0xFFFFFF, 0x000000);
    public static Color Botao => C(0xFDFDFD, 0x323232);
    public static Color BotaoSobre => C(0xF0F0F0, 0x3A3A3A);
    public static Color BotaoAperta => C(0xE6E6E6, 0x272727);
    public static Color BotaoBorda => C(0xD2D2D2, 0x464646);
    public static Color Sobre => C(0xE6E6E6, 0x333333);
    public static Color Mensagem => C(0xF9F9F9, 0x202020);
    public static Color MensagemBorda => C(0xD9D9D9, 0x3C3C3C);
    public static Color Trilho => C(0xD9D9D9, 0x454545);
    public static Color Erro => C(0xFDE7E9, 0x442726);
    public static Color ErroBorda => C(0xF1C6CA, 0x5C3533);

    /// Barra de titulo no tema; com cor, ela se junta ao resto da janela (Windows 11).
    public static void Janela(Form f, bool juntar)
    {
        int escuro = Escuro ? 1 : 0;
        DwmSetWindowAttribute(f.Handle, 20, ref escuro, 4);
        if (!juntar) return;
        int fundo = ColorTranslator.ToWin32(Fundo), texto = ColorTranslator.ToWin32(Texto);
        DwmSetWindowAttribute(f.Handle, 35, ref fundo, 4); DwmSetWindowAttribute(f.Handle, 36, ref texto, 4);
    }
    [DllImport("dwmapi.dll")] static extern int DwmSetWindowAttribute(IntPtr h, int a, ref int v, int t);
}

/// Desenho comum aos controles.
static class Traco
{
    public static readonly string Icones = FontFamily.Families.Any(f => f.Name == "Segoe Fluent Icons") ? "Segoe Fluent Icons" : "Segoe MDL2 Assets";
    public const TextFormatFlags Linha1 = TextFormatFlags.VerticalCenter | TextFormatFlags.SingleLine | TextFormatFlags.NoPrefix | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPadding;
    public const TextFormatFlags Meio = Linha1 | TextFormatFlags.HorizontalCenter;

    /// Medidas no tamanho de letra do monitor onde a janela esta.
    public static int E(this Control c, float v) => (int)Math.Round(v * (c.FindForm() ?? c).DeviceDpi / 96f);

    public static GraphicsPath Redondo(RectangleF r, float raio)
    {
        var p = new GraphicsPath(); float d = Math.Max(1, raio * 2);
        p.AddArc(r.X, r.Y, d, d, 180, 90); p.AddArc(r.Right - d, r.Y, d, d, 270, 90);
        p.AddArc(r.Right - d, r.Bottom - d, d, d, 0, 90); p.AddArc(r.X, r.Bottom - d, d, d, 90, 90);
        p.CloseFigure(); return p;
    }
    public static void Caixa(Graphics g, RectangleF r, float raio, Color dentro, Color? borda = null, float grossa = 1)
    {
        g.SmoothingMode = SmoothingMode.AntiAlias;
        r.Inflate(-grossa / 2, -grossa / 2);
        using var p = Redondo(r, raio);
        if (dentro.A > 0) { using var b = new SolidBrush(dentro); g.FillPath(b, p); }
        if (borda is { } c) { using var l = new Pen(c, grossa); g.DrawPath(l, p); }
    }
    public static void Foco(Control c, Graphics g, bool mostrar) { if (mostrar) Caixa(g, new RectangleF(0, 0, c.Width, c.Height), c.E(4), Color.Transparent, Tema.Texto, c.E(2)); }
    public static void Icone(Control c, Graphics g, string s, Rectangle r, float px, Color cor)
    {
        using var f = new Font(Icones, c.E(px), GraphicsUnit.Pixel);
        TextRenderer.DrawText(g, s, f, r, cor, Meio);
    }
    public static int Largura(string t, Font f) => TextRenderer.MeasureText(t, f, Size.Empty, TextFormatFlags.NoPrefix | TextFormatFlags.SingleLine | TextFormatFlags.NoPadding).Width;
}

enum Jeito { Principal, Comum, Sutil }

sealed class BotaoWin : Button
{
    public Jeito Jeito = Jeito.Comum;
    public string Seta = ""; // desenho antes do texto
    public int Desenho = 10; // o tamanho dele
    bool sobre, aperta;
    public BotaoWin() => SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer, true);
    public int Ideal => Traco.Largura(Text, Font) + this.E(Seta != "" ? 34 + Desenho : 34);
    protected override void OnMouseEnter(EventArgs e) { sobre = true; Invalidate(); base.OnMouseEnter(e); }
    protected override void OnMouseLeave(EventArgs e) { sobre = aperta = false; Invalidate(); base.OnMouseLeave(e); }
    protected override void OnMouseDown(MouseEventArgs e) { aperta = true; Invalidate(); base.OnMouseDown(e); }
    protected override void OnMouseUp(MouseEventArgs e) { aperta = false; Invalidate(); base.OnMouseUp(e); }
    protected override void OnPaint(PaintEventArgs e)
    {
        var g = e.Graphics; g.Clear(Parent!.BackColor);
        var r = new RectangleF(0, 0, Width, Height);
        var texto = Enabled ? Tema.Texto : Tema.Apagado;
        if (Jeito == Jeito.Principal)
        {
            Traco.Caixa(g, r, this.E(4), !Enabled ? Tema.Trilho : aperta ? Tema.DestaqueAperta : sobre ? Tema.DestaqueSobre : Tema.Destaque);
            texto = Enabled ? Tema.NoDestaque : Tema.Fraco;
        }
        else if (Jeito == Jeito.Comum) Traco.Caixa(g, r, this.E(4), aperta ? Tema.BotaoAperta : sobre ? Tema.BotaoSobre : Tema.Botao, Tema.BotaoBorda);
        else if (sobre) Traco.Caixa(g, r, this.E(4), Tema.Sobre);
        if (Seta == "") TextRenderer.DrawText(g, Text, Font, ClientRectangle, texto, Traco.Meio);
        else
        {
            Traco.Icone(this, g, Seta, new Rectangle(this.E(12), 0, this.E(Desenho + 2), Height), Desenho, texto);
            TextRenderer.DrawText(g, Text, Font, new Rectangle(this.E(22 + Desenho), 0, Width - this.E(22 + Desenho), Height), texto, Traco.Linha1);
        }
        Traco.Foco(this, g, Focused && ShowFocusCues);
    }
}

/// Aba: escolhida, ganha o traco de destaque embaixo. Por ser RadioButton, as setas do teclado trocam de aba.
sealed class AbaWin : RadioButton
{
    bool sobre;
    public Font Forte = DefaultFont;
    public AbaWin() { SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer, true); AutoSize = false; AccessibleRole = AccessibleRole.PageTab; }
    public int Ideal => Traco.Largura(Text, Forte) + this.E(26);
    protected override void OnMouseEnter(EventArgs e) { sobre = true; Invalidate(); base.OnMouseEnter(e); }
    protected override void OnMouseLeave(EventArgs e) { sobre = false; Invalidate(); base.OnMouseLeave(e); }
    protected override void OnPaint(PaintEventArgs e)
    {
        var g = e.Graphics; g.Clear(Parent!.BackColor);
        if (sobre) Traco.Caixa(g, new RectangleF(0, 0, Width, Height), this.E(4), Tema.Sobre);
        TextRenderer.DrawText(g, Text, Checked ? Forte : Font, new Rectangle(0, 0, Width, Height - this.E(3)), Checked ? Tema.Texto : Tema.Fraco, Traco.Meio);
        if (Checked) Traco.Caixa(g, new RectangleF(this.E(12), Height - this.E(6), Width - this.E(24), this.E(3)), this.E(1.5f), Tema.Destaque);
        Traco.Foco(this, g, Focused && ShowFocusCues);
    }
}

/// Chave de ligar e desligar, com "Ativado" ao lado.
sealed class ChaveWin : CheckBox
{
    public ChaveWin() { SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer, true); AutoSize = false; Cursor = Cursors.Hand; }
    protected override void OnPaint(PaintEventArgs e)
    {
        var g = e.Graphics; g.Clear(Parent!.BackColor);
        int l = this.E(40), a = this.E(20), bola = this.E(12), m = this.E(4), x = Width - l - m, y = (Height - a) / 2;
        TextRenderer.DrawText(g, Checked ? T("Ativado") : T("Desativado"), Font, new Rectangle(0, 0, x - this.E(10), Height), Enabled ? Tema.Texto : Tema.Apagado, Traco.Linha1 | TextFormatFlags.Right);
        var r = new RectangleF(x, y, l, a);
        if (Checked) Traco.Caixa(g, r, a / 2f, Enabled ? Tema.Destaque : Tema.Trilho); else Traco.Caixa(g, r, a / 2f - .5f, Color.Transparent, Enabled ? Tema.CampoBase : Tema.Trilho);
        using (var b = new SolidBrush(!Enabled ? Tema.Apagado : Checked ? Tema.NoDestaque : Tema.Fraco)) g.FillEllipse(b, Checked ? x + l - bola - m : x + m, y + (a - bola) / 2f, bola, bola);
        Traco.Foco(this, g, Focused && ShowFocusCues);
    }
}

sealed class MarcaWin : CheckBox
{
    public MarcaWin() { SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer, true); AutoSize = false; }
    public int Ideal => Traco.Largura(Text, Font) + this.E(36);
    protected override void OnPaint(PaintEventArgs e)
    {
        var g = e.Graphics; g.Clear(Parent!.BackColor);
        int a = this.E(18), y = (Height - a) / 2;
        Traco.Caixa(g, new RectangleF(1, y, a, a), this.E(3), Checked ? Tema.Destaque : Tema.Campo, Checked ? null : Tema.CampoBase);
        if (Checked) Traco.Icone(this, g, "\uE73E", new Rectangle(1, y, a, a), 12, Tema.NoDestaque);
        TextRenderer.DrawText(g, Text, Font, new Rectangle(a + this.E(10), 0, Width - a - this.E(10), Height), Tema.Texto, Traco.Linha1);
        Traco.Foco(this, g, Focused && ShowFocusCues);
    }
}

/// Menu no visual do Windows 11, com o item atual marcado.
sealed class MenuWin : ToolStripProfessionalRenderer
{
    protected override void OnRenderToolStripBackground(ToolStripRenderEventArgs e) => e.Graphics.Clear(Tema.Cartao);
    protected override void OnRenderImageMargin(ToolStripRenderEventArgs e) { }
    protected override void OnRenderToolStripBorder(ToolStripRenderEventArgs e) { }
    protected override void OnRenderItemCheck(ToolStripItemImageRenderEventArgs e) { }
    protected override void OnRenderArrow(ToolStripArrowRenderEventArgs e) { e.ArrowColor = Tema.Texto; base.OnRenderArrow(e); }
    protected override void OnRenderMenuItemBackground(ToolStripItemRenderEventArgs e)
    {
        var g = e.Graphics; var c = e.ToolStrip!; bool atual = e.Item is ToolStripMenuItem { Checked: true };
        if (e.Item.Selected || atual) Traco.Caixa(g, new RectangleF(c.E(4), 1, e.Item.Width - c.E(8), e.Item.Height - 2), c.E(4), e.Item.Selected ? Tema.Sobre : Tema.Rodape);
        if (atual) Traco.Caixa(g, new RectangleF(c.E(4), e.Item.Height / 2f - c.E(8), c.E(3), c.E(16)), c.E(1.5f), Tema.Destaque);
    }
    protected override void OnRenderItemText(ToolStripItemTextRenderEventArgs e) =>
        TextRenderer.DrawText(e.Graphics, e.Text, e.TextFont, new Rectangle(e.ToolStrip!.E(16), 0, e.Item.Width - e.ToolStrip!.E(20), e.Item.Height), Tema.Texto, Traco.Linha1);

    public static ContextMenuStrip Novo() { var m = new ContextMenuStrip { Renderer = new MenuWin(), ShowImageMargin = false, ShowCheckMargin = false }; m.HandleCreated += (_, _) => { int r = 2; DwmSetWindowAttribute(m.Handle, 33, ref r, 4); }; return m; }
    [DllImport("dwmapi.dll")] static extern int DwmSetWindowAttribute(IntPtr h, int a, ref int v, int t);
}

/// Lista que abre embaixo de um controle, com o item atual marcado. Rola com a rodinha; Enter escolhe e Esc fecha.
sealed class ListaAberta : ToolStripDropDown
{
    readonly ListBox lista = new() { BorderStyle = BorderStyle.None, DrawMode = DrawMode.OwnerDrawFixed, IntegralHeight = false };
    readonly object? atual;
    readonly Action<object> escolher;
    public ListaAberta(Control dono, IEnumerable<object> itens, object? atual, Action<object> escolher)
    {
        (this.atual, this.escolher) = (atual, escolher);
        int alto = dono.E(34), m = dono.E(4);
        BackColor = lista.BackColor = Tema.Cartao; Renderer = new MenuWin(); Padding = new Padding(1, m, 1, m); DropShadowEnabled = true;
        lista.Font = dono.Font; lista.ItemHeight = alto; lista.AccessibleName = dono.AccessibleName;
        lista.Items.AddRange([.. itens]);
        lista.SelectedItem = atual;
        lista.DrawItem += Desenhar;
        lista.MouseMove += (_, e) => { int i = lista.IndexFromPoint(e.Location); if (i >= 0 && i != lista.SelectedIndex) lista.SelectedIndex = i; };
        lista.MouseClick += (_, e) => { if (lista.IndexFromPoint(e.Location) >= 0) Escolher(); };
        lista.KeyDown += (_, e) => { if (e.KeyCode is Keys.Enter or Keys.Space) { e.Handled = true; Escolher(); } };
        lista.HandleCreated += (_, _) => SetWindowTheme(lista.Handle, Tema.Escuro ? "DarkMode_Explorer" : "Explorer", null);
        Items.Add(new ToolStripControlHost(lista) { AutoSize = false, Margin = Padding.Empty, Padding = Padding.Empty, Size = new Size(dono.Width - 2, alto * Math.Min(10, lista.Items.Count)) });
        Opened += (_, _) => lista.Focus();
        Closed += (_, _) => dono.BeginInvoke(Dispose);
        Show(dono, new Point(0, dono.Height + dono.E(2)));
    }
    void Escolher() { if (lista.SelectedItem is not { } o) return; Close(ToolStripDropDownCloseReason.ItemClicked); escolher(o); }
    void Desenhar(object? _, DrawItemEventArgs e)
    {
        if (e.Index < 0) return;
        var g = e.Graphics; var r = e.Bounds; var o = lista.Items[e.Index]; bool este = e.State.HasFlag(DrawItemState.Selected), marcado = o.Equals(atual);
        using (var b = new SolidBrush(Tema.Cartao)) g.FillRectangle(b, r);
        if (este || marcado) Traco.Caixa(g, new RectangleF(r.X + lista.E(4), r.Y + 1, r.Width - lista.E(8), r.Height - 2), lista.E(4), este ? Tema.Sobre : Tema.Rodape);
        if (marcado) Traco.Caixa(g, new RectangleF(r.X + lista.E(4), r.Y + r.Height / 2f - lista.E(8), lista.E(3), lista.E(16)), lista.E(1.5f), Tema.Destaque);
        TextRenderer.DrawText(g, o.ToString(), lista.Font, new Rectangle(r.X + lista.E(16), r.Y, r.Width - lista.E(20), r.Height), Tema.Texto, Traco.Linha1);
    }
    protected override void OnHandleCreated(EventArgs e) { base.OnHandleCreated(e); int r = 2; DwmSetWindowAttribute(Handle, 33, ref r, 4); }
    [DllImport("dwmapi.dll")] static extern int DwmSetWindowAttribute(IntPtr h, int a, ref int v, int t);
    [DllImport("uxtheme.dll", CharSet = CharSet.Unicode)] static extern int SetWindowTheme(IntPtr h, string nome, string? ids);
}

/// Escolha entre opcoes fixas. As setas trocam; Espaco, F4 e Alt+Seta abrem a lista.
sealed class ListaWin : Control
{
    public readonly List<object> Items = [];
    object? atual;
    bool sobre;
    public event EventHandler? SelectedIndexChanged;
    [System.ComponentModel.DesignerSerializationVisibility(System.ComponentModel.DesignerSerializationVisibility.Hidden)]
    public object? SelectedItem
    {
        get => atual;
        set { if (Equals(atual, value)) return; atual = value; Invalidate(); AccessibilityNotifyClients(AccessibleEvents.ValueChange, -1); SelectedIndexChanged?.Invoke(this, EventArgs.Empty); }
    }
    public ListaWin()
    {
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.Selectable | ControlStyles.ResizeRedraw, true);
        TabStop = true; AccessibleRole = AccessibleRole.ComboBox;
    }
    void Abrir() { Focus(); _ = new ListaAberta(this, Items, atual, o => SelectedItem = o); }
    protected override AccessibleObject CreateAccessibilityInstance() => new Acesso(this);
    sealed class Acesso(ListaWin l) : ControlAccessibleObject(l) { public override string? Value { get => l.atual?.ToString(); set { } } }
    protected override void OnMouseEnter(EventArgs e) { sobre = true; Invalidate(); base.OnMouseEnter(e); }
    protected override void OnMouseLeave(EventArgs e) { sobre = false; Invalidate(); base.OnMouseLeave(e); }
    protected override void OnMouseDown(MouseEventArgs e) { base.OnMouseDown(e); if (e.Button == MouseButtons.Left) Abrir(); }
    protected override void OnGotFocus(EventArgs e) { base.OnGotFocus(e); Invalidate(); }
    protected override void OnLostFocus(EventArgs e) { base.OnLostFocus(e); Invalidate(); }
    protected override bool IsInputKey(Keys k) => k is Keys.Up or Keys.Down || base.IsInputKey(k);
    protected override void OnKeyDown(KeyEventArgs e)
    {
        base.OnKeyDown(e);
        if (e.KeyData is Keys.Space or Keys.F4 or (Keys.Alt | Keys.Down)) { Abrir(); e.Handled = true; }
        else if (e.KeyData is Keys.Up or Keys.Down && Items.Count > 0)
        {
            SelectedItem = Items[Math.Clamp(Items.IndexOf(atual!) + (e.KeyData == Keys.Up ? -1 : 1), 0, Items.Count - 1)]; e.Handled = true;
        }
    }
    protected override void OnPaint(PaintEventArgs e)
    {
        var g = e.Graphics; g.Clear(Parent!.BackColor);
        Traco.Caixa(g, new RectangleF(0, 0, Width, Height), this.E(4), sobre ? Tema.BotaoSobre : Tema.Botao, Tema.BotaoBorda);
        TextRenderer.DrawText(g, atual?.ToString(), Font, new Rectangle(this.E(11), 0, Width - this.E(42), Height), Tema.Texto, Traco.Linha1);
        Traco.Icone(this, g, "\uE70D", new Rectangle(Width - this.E(30), 0, this.E(20), Height), 10, Tema.Texto);
        Traco.Foco(this, g, Focused && ShowFocusCues);
    }
}

/// Campo de texto do Windows 11. Com Opcoes, ganha a seta e a lista.
sealed class CampoWin : Control
{
    public readonly TextBox Caixa = new() { BorderStyle = BorderStyle.None };
    public string[]? Opcoes;
    public event Action<string>? Escolheu;
    public CampoWin()
    {
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
        TabStop = false; Cursor = Cursors.IBeam;
        Controls.Add(Caixa);
        Caixa.GotFocus += (_, _) => Invalidate(); Caixa.LostFocus += (_, _) => Invalidate();
        Caixa.KeyDown += (_, e) => { if (Opcoes is { Length: > 0 } && e.KeyCode is Keys.Down or Keys.F4) { Abrir(); e.Handled = true; } };
    }
#pragma warning disable CS8764, CS8765
    public override string Text { get => Caixa.Text; set => Caixa.Text = value; }
#pragma warning restore CS8764, CS8765
    public void Pintar() { Caixa.BackColor = Tema.Campo; Caixa.ForeColor = Tema.Texto; Invalidate(); }
    bool TemSeta => Opcoes is { Length: > 0 };
    void Abrir() { if (TemSeta) _ = new ListaAberta(this, Opcoes!, Text, o => { Escolheu?.Invoke((string)o); Caixa.Focus(); Caixa.SelectAll(); }); }
    protected override void OnGotFocus(EventArgs e) { base.OnGotFocus(e); Caixa.Focus(); }
    protected override void OnMouseMove(MouseEventArgs e) { base.OnMouseMove(e); Cursor = TemSeta && e.X > Width - this.E(34) ? Cursors.Default : Cursors.IBeam; }
    protected override void OnMouseDown(MouseEventArgs e) { base.OnMouseDown(e); Caixa.Focus(); if (e.X > Width - this.E(34)) Abrir(); }
    protected override void OnLayout(LayoutEventArgs e)
    {
        base.OnLayout(e);
        Caixa.SetBounds(this.E(11), (Height - Caixa.PreferredHeight) / 2, Width - this.E(TemSeta ? 46 : 22), Caixa.PreferredHeight);
    }
    protected override void OnPaint(PaintEventArgs e)
    {
        var g = e.Graphics; g.Clear(Parent!.BackColor);
        Traco.Caixa(g, new RectangleF(0, 0, Width, Height), this.E(4), Tema.Campo, Tema.CampoBorda);
        // A linha de baixo e mais forte, e fica na cor de destaque quando se digita.
        int f = Caixa.Focused ? this.E(2) : 1;
        using (var p = Traco.Redondo(new RectangleF(0, 0, Width, Height), this.E(4)))
        using (var b = new SolidBrush(Caixa.Focused ? Tema.Destaque : Tema.CampoBase)) { g.SetClip(new Rectangle(0, Height - f, Width, f)); g.FillPath(b, p); g.ResetClip(); }
        if (TemSeta) Traco.Icone(this, g, "\uE70D", new Rectangle(Width - this.E(30), 0, this.E(20), Height), 10, Tema.Texto);
    }
}

/// Cartao de opcao: icone, nome, uma frase e o controle a direita. Sem nome, so agrupa o que estiver dentro.
sealed class CartaoWin : Panel
{
    public bool Liso; // sem moldura, da cor da janela
    readonly string icone, nome, frase;
    public readonly Control? Controle;
    public Font Pequena = DefaultFont;
    public CartaoWin(string icone = "", string nome = "", string frase = "", Control? controle = null)
    {
        (this.icone, this.nome, this.frase, Controle) = (icone, nome, frase, controle);
        SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
        if (controle != null) { controle.AccessibleName = nome; controle.AccessibleDescription = frase; Controls.Add(controle); }
    }
    public void Pintar() { BackColor = Liso ? Tema.Fundo : Tema.Cartao; Invalidate(true); }
    protected override void OnPaintBackground(PaintEventArgs e) { }
    protected override void OnPaint(PaintEventArgs e)
    {
        var g = e.Graphics; g.Clear(Parent!.BackColor);
        if (!Liso) Traco.Caixa(g, new RectangleF(0, 0, Width, Height), this.E(6), Tema.Cartao, Tema.Linha);
        if (nome == "") return;
        Traco.Icone(this, g, icone, new Rectangle(this.E(14), 0, this.E(24), Height), 18, Tema.Texto);
        int x = this.E(52), l = (Controle?.Left ?? Width) - this.E(12) - x;
        const TextFormatFlags f = TextFormatFlags.WordBreak | TextFormatFlags.NoPadding | TextFormatFlags.NoPrefix | TextFormatFlags.EndEllipsis;
        int a1 = TextRenderer.MeasureText(g, nome, Font, new Size(l, 0), f).Height, a2 = TextRenderer.MeasureText(g, frase, Pequena, new Size(l, 0), f).Height, y = (Height - a1 - a2) / 2;
        TextRenderer.DrawText(g, nome, Font, new Rectangle(x, y, l, a1), Tema.Texto, f);
        TextRenderer.DrawText(g, frase, Pequena, new Rectangle(x, y + a1, l, a2), Tema.Fraco, f);
    }
}

/// Aviso de erro acima do rodape.
sealed class AvisoWin : Control
{
    public AvisoWin() { SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true); TabStop = false; AccessibleRole = AccessibleRole.Alert; }
    const TextFormatFlags f = TextFormatFlags.WordBreak | TextFormatFlags.NoPadding | TextFormatFlags.NoPrefix;
    public int Altura(int l) => TextRenderer.MeasureText(Text, Font, new Size(l - this.E(56), 0), f).Height + this.E(24);
    protected override void OnPaint(PaintEventArgs e)
    {
        var g = e.Graphics; g.Clear(Parent!.BackColor);
        Traco.Caixa(g, new RectangleF(0, 0, Width, Height), this.E(6), Tema.Erro, Tema.ErroBorda);
        Traco.Icone(this, g, "\uE783", new Rectangle(this.E(12), this.E(12), this.E(20), this.E(20)), 16, Tema.Escuro ? Color.FromArgb(255, 153, 164) : Color.FromArgb(196, 43, 28));
        TextRenderer.DrawText(g, Text, Font, new Rectangle(this.E(44), this.E(12), Width - this.E(56), Height - this.E(24)), Tema.Texto, f);
    }
}
