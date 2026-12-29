using System.Runtime.InteropServices;

namespace CommandRemoteDesktop;

/// A barra da tela cheia, igual a do RDP no Windows 11 (mesmas medidas, cor e icones): alfinete e sinal a esquerda, nome no meio, janela a direita.
sealed class Barra : Form
{
    static readonly Color Fundo = Color.FromArgb(32, 32, 32), Aceso = Color.FromArgb(56, 56, 56), Vermelho = Color.FromArgb(196, 43, 28);
    static readonly string FonteIcones = FontFamily.Families.Any(f => f.Name == "Segoe Fluent Icons") ? "Segoe Fluent Icons" : "Segoe MDL2 Assets";
    readonly string nome;
    readonly (string Dica, Action Acao)[] botoes; // alfinete, sinal, minimizar, restaurar, fechar
    readonly ContextMenuStrip menu = MenuWin.Novo();
    readonly ToolTip dica = new();
    int sobre = -1, sinal = 4, deslocada;
    Point? arrastando;

    public bool Fixa { get; private set; }
    public bool MenuAberto => menu.Visible;
    /// De 0 a 4 barrinhas, conforme o atraso da rede.
    public void MostrarSinal(int n)
    {
        if (sinal == n) return;
        sinal = n;
        if (sobre == 1) dica.SetToolTip(this, Dica(1));
        Invalidate();
    }
    string Dica(int i) => i switch
    {
        0 when Fixa => T("Soltar a barra"),
        1 => T(sinal switch { 4 => "Internet boa", 3 => "Internet média", 0 => "Sem resposta do Mac", _ => "Internet fraca" }) + "\n" + botoes[1].Dica,
        _ => botoes[i].Dica,
    };

    public Barra(string nome, Action minimizar, Action restaurar, Action fechar, Func<int> qualidade, Action<int> mudarQualidade)
    {
        this.nome = nome;
        FormBorderStyle = FormBorderStyle.None;
        ShowInTaskbar = false;
        StartPosition = FormStartPosition.Manual;
        AutoScaleMode = AutoScaleMode.None;
        BackColor = Fundo;
        DoubleBuffered = true;
        foreach (var (rotulo, mbps) in Maquina.Qualidades) menu.Items.Add(T(rotulo), null, (_, _) => mudarQualidade(mbps)).Tag = mbps;
        menu.Opening += (_, _) => { foreach (ToolStripMenuItem i in menu.Items) i.Checked = (int)i.Tag! == qualidade(); };
        botoes =
        [
            (T("Fixar a barra"), () => Fixa = !Fixa),
            (T("Qualidade do vídeo"), () => menu.Show(this, new Point(Area(1).Left, Height))),
            (T("Minimizar"), () => { Hide(); minimizar(); }),
            (T("Sair da tela cheia"), () => { Hide(); restaurar(); }),
            (T("Desconectar"), () => { Hide(); fechar(); }),
        ];
    }

    int E(double v) => (int)Math.Round(v * DeviceDpi / 96);

    /// Posiciona no alto da tela dada e mostra.
    public void Aparecer(Form dono, Rectangle tela)
    {
        _ = Handle;
        using var f = new Font("Segoe UI", E(15), GraphicsUnit.Pixel);
        int l = Math.Min(Math.Max(E(449), TextRenderer.MeasureText(nome, f).Width + 2 * E(160)), tela.Width - E(40)), a = E(32);
        deslocada = Math.Clamp(deslocada, -(tela.Width - l) / 2, (tela.Width - l) / 2);
        Bounds = new Rectangle(tela.Left + (tela.Width - l) / 2 + deslocada, tela.Top, l, a);
        Show(dono);
    }

    Rectangle Area(int i)
    {
        int b = E(48), m = E(8);
        return i < 2 ? new Rectangle(m + i * b, 0, b, Height) : new Rectangle(Width - m - (5 - i) * b, 0, b, Height);
    }
    int Em(Point p) { for (int i = 0; i < 5; i++) if (Area(i).Contains(p)) return i; return -1; }

    protected override void OnPaint(PaintEventArgs e)
    {
        var g = e.Graphics;
        g.TextRenderingHint = System.Drawing.Text.TextRenderingHint.ClearTypeGridFit;
        if (sobre >= 0) { using var f = new SolidBrush(sobre == 4 ? Vermelho : Aceso); g.FillRectangle(f, Area(sobre)); }
        void Icone(int i, string s, int px, FontStyle traco = FontStyle.Bold)
        {
            using var f = new Font(FonteIcones, E(px), traco, GraphicsUnit.Pixel);
            TextRenderer.DrawText(g, s, f, Area(i), Color.White, TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.NoPadding);
        }
        Icone(0, Fixa ? "\uE77A" : "\uE718", 18); Icone(3, "\uE923", 14, FontStyle.Regular); Icone(4, "\uE8BB", 12);

        var s = Area(1);
        int larg = E(4), vao = E(2), pe = s.Top + (s.Height + E(18)) / 2, x = s.Left + (s.Width - 4 * larg - 3 * vao) / 2;
        using var cheio = new SolidBrush(Color.White);
        g.FillRectangle(cheio, Area(2).Left + (Area(2).Width - E(12)) / 2, Height / 2 - E(1), E(12), Math.Max(1, E(1.3)));
        using var vazio = new SolidBrush(Color.FromArgb(90, 255, 255, 255));
        for (int i = 0; i < 4; i++) { int h = E(8 + i * 3); g.FillRectangle(i < sinal ? cheio : vazio, x + i * (larg + vao), pe - h, larg, h); }

        using var letra = new Font("Segoe UI", E(15), GraphicsUnit.Pixel);
        var meio = new Rectangle(Area(2).Width * 3 + E(8), 0, Width - 2 * (Area(2).Width * 3 + E(8)), Height);
        TextRenderer.DrawText(g, nome, letra, meio, Color.White, TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.EndEllipsis);
    }

    protected override void OnMouseDown(MouseEventArgs e)
    {
        base.OnMouseDown(e);
        if (e.Button == MouseButtons.Left && Em(e.Location) < 0) arrastando = new Point(MousePosition.X - Left, Left - deslocada);
    }

    protected override void OnMouseMove(MouseEventArgs e)
    {
        base.OnMouseMove(e);
        if (arrastando is { } a)
        {
            var t = Screen.FromControl(this).Bounds;
            Left = Math.Clamp(MousePosition.X - a.X, t.Left, t.Right - Width);
            deslocada = Left - a.Y;
            return;
        }
        int i = Em(e.Location);
        if (i == sobre) return;
        sobre = i;
        dica.SetToolTip(this, i < 0 ? null : Dica(i));
        Invalidate();
    }

    protected override void OnMouseUp(MouseEventArgs e)
    {
        base.OnMouseUp(e);
        bool arrastou = arrastando != null;
        arrastando = null;
        int i = Em(e.Location);
        if (arrastou || e.Button != MouseButtons.Left || i < 0) return;
        botoes[i].Acao();
        if (!IsDisposed) Invalidate();
    }

    protected override void OnMouseLeave(EventArgs e) { base.OnMouseLeave(e); sobre = -1; Invalidate(); }
    protected override void Dispose(bool d) { if (d) { menu.Dispose(); dica.Dispose(); } base.Dispose(d); }

    protected override void OnHandleCreated(EventArgs e)
    {
        base.OnHandleCreated(e);
        int sim = 1, redondo = 2; // cantos arredondados e contorno do proprio Windows 11, como na barra do RDP
        DwmSetWindowAttribute(Handle, 20, ref sim, 4);
        DwmSetWindowAttribute(Handle, 33, ref redondo, 4);
    }
    [DllImport("dwmapi.dll")] static extern int DwmSetWindowAttribute(IntPtr h, int qual, ref int valor, int tam);

    protected override bool ShowWithoutActivation => true;
    protected override CreateParams CreateParams { get { var c = base.CreateParams; c.ExStyle |= 0x08000000; return c; } } // WS_EX_NOACTIVATE
}

/// Resolucoes que o monitor aceita (abaixo de 1024x720 o macOS nao aceita).
static class Monitor_
{
    public static List<Size> Resolucoes(string aparelho)
    {
        var l = new HashSet<Size>();
        var m = new Modo { tam = (ushort)Marshal.SizeOf<Modo>() };
        for (int i = 0; EnumDisplaySettings(aparelho, i, ref m); i++) if (m.largura >= 1024 && m.altura >= 720 && m.largura <= 5120 && m.altura <= 2880) l.Add(new Size(m.largura, m.altura));
        return [.. l.OrderByDescending(s => s.Width).ThenByDescending(s => s.Height)];
    }

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    struct Modo
    {
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string nome;
        public ushort versao, versaoDriver, tam, extra; public uint campos;
        public int x, y, orientacao, fixa;
        public short cor, duplex, resY, ttOpcao, junta;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string formulario;
        public ushort dpi; public int bits, largura, altura, marcas, hz, a, b, c, d, e, f, g, h;
    }
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern bool EnumDisplaySettings(string aparelho, int i, ref Modo m);
}
