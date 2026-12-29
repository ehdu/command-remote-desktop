namespace CommandRemoteDesktop;

/// Primeira conexao com um Mac: a pessoa confere se quem respondeu e mesmo ele, antes de a senha sair daqui.
sealed class TelaCodigo : Form
{
    readonly Label titulo = new() { Text = T("É mesmo o seu Mac?") }, texto = new() { Text = T("Na tela do Mac, clique no ícone do Command Remote Desktop, na barra de menus do alto. O código tem de ser igual a este:") };
    readonly Label codigo = new() { TextAlign = ContentAlignment.MiddleCenter }, nota = new() { Text = T("Se for diferente, cancele. A sua senha ainda não foi enviada.") };
    readonly BotaoWin sim = new() { Text = T("É igual, conectar"), Jeito = Jeito.Principal, DialogResult = DialogResult.OK }, nao = new() { Text = T("Cancelar"), DialogResult = DialogResult.Cancel };

    public TelaCodigo(string identidade)
    {
        Text = Program.Nome; Icon = Program.Icone;
        codigo.Text = Codigo(identidade); codigo.AccessibleName = T("Código do Mac") + " " + codigo.Text;
        AutoScaleMode = AutoScaleMode.None; FormBorderStyle = FormBorderStyle.FixedDialog; MaximizeBox = MinimizeBox = ShowInTaskbar = false;
        StartPosition = FormStartPosition.CenterParent;
        Controls.AddRange([titulo, texto, codigo, nota, nao, sim]);
        CancelButton = nao; ActiveControl = nao; // Enter sem ler nao pode aceitar
        BackColor = Tema.Fundo; ForeColor = Tema.Texto; codigo.BackColor = Tema.Rodape; nota.ForeColor = Tema.Fraco;
    }
    protected override void OnHandleCreated(EventArgs e) { base.OnHandleCreated(e); Tema.Janela(this, true); }
    protected override void OnLoad(EventArgs e) { Arrumar(); base.OnLoad(e); }
    protected override void OnDpiChanged(DpiChangedEventArgs e) { base.OnDpiChanged(e); Arrumar(); }

    void Arrumar()
    {
        int E(float v) => Traco.E(this, v);
        int m = E(28), l = E(440), y = E(22);
        Font = new("Segoe UI", E(14), GraphicsUnit.Pixel);
        titulo.Font = new("Segoe UI Semibold", E(20), GraphicsUnit.Pixel); codigo.Font = new("Consolas", E(25), FontStyle.Bold, GraphicsUnit.Pixel);
        void Por(Label r, int depois) { int a = TextRenderer.MeasureText(r.Text, r.Font, new Size(l, 0), TextFormatFlags.WordBreak).Height; r.SetBounds(m, y, l, a + E(2)); y += a + E(depois); }
        Por(titulo, 12); Por(texto, 16);
        codigo.SetBounds(m, y, l, E(64)); y += E(64 + 16);
        Por(nota, 24);
        int ls = Math.Max(E(130), sim.Ideal), ln = Math.Max(E(110), nao.Ideal);
        sim.SetBounds(m + l - ls, y, ls, E(34)); nao.SetBounds(m + l - ls - E(8) - ln, y, ln, E(34));
        ClientSize = new Size(l + 2 * m, y + E(34 + 22));
    }

    /// Os primeiros 80 bits, do mesmo jeito que o Mac mostra (Identidade.swift). Sem 0, 1, I e O, faceis de confundir.
    public static string Codigo(string identidade)
    {
        const string letras = "23456789ABCDEFGHJKLMNPQRSTUVWXYZ";
        var h = Convert.FromHexString(identidade);
        var s = new System.Text.StringBuilder();
        for (int i = 0; i < 16; i++)
        {
            int bit = i * 5, v = (h[bit / 8] << 8 | h[bit / 8 + 1]) >> (11 - bit % 8) & 31;
            if (i > 0 && i % 4 == 0) s.Append('-');
            s.Append(letras[v]);
        }
        return s.ToString();
    }
}
