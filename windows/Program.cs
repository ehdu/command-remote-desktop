using System.Runtime.InteropServices;

namespace CommandRemoteDesktop;

static class Program
{
    public const string NomeCurto = "Command Remote Desktop";
    public static string Nome => T("Command Remote Desktop Connection");

    public static Icon Icone { get; } = new(typeof(Program).Assembly.GetManifestResourceStream("app.ico")!);

    [STAThread]
    static void Main(string[] args)
    {
        ApplicationConfiguration.Initialize();
        if (args is ["--teste", var arquivo]) { Application.Run(new TelaSessao(null, "teste", arquivo)); return; }
        // Clicaram num Mac no menu da barra de tarefas.
        var direto = args is [Recentes.Comando, var e] ? e : null;
        if (direto != null && Recentes.TrazerParaFrente(direto)) return;
        Application.Run(new TelaLogin(direto));
    }
}

static class Registro
{
    public static string Pasta { get; set; } = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "CommandRemoteDesktop");
    static readonly Lock trava = new();
    public static void Escrever(string t)
    {
        try
        {
            lock (trava)
            {
                Directory.CreateDirectory(Pasta);
                var arq = Path.Combine(Pasta, "registro.txt");
                if (File.Exists(arq) && new FileInfo(arq).Length > 500_000) File.Delete(arq);
                File.AppendAllText(arq, $"{DateTime.Now:dd/MM HH:mm:ss.fff} {t}{Environment.NewLine}");
            }
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException) { } // ficar sem registro nao pode derrubar o app
    }
}

sealed class AreaVideo : Control
{
    [DllImport("user32.dll")] public static extern IntPtr SetCursor(IntPtr h);
    public event Action<short>? RodaHorizontal;
    public IntPtr CursorMac;
    public bool Vazia = true; // ate a primeira imagem
    Image? fundo;
    /// A mesa do Mac, desfocada, enquanto a conexao termina.
    public void PorFundo(byte[] jpeg)
    {
        try { fundo = new Bitmap(new MemoryStream(jpeg)); Invalidate(); } catch (ArgumentException) { }
    }
    protected override void OnResize(EventArgs e) { base.OnResize(e); if (Vazia) Invalidate(); }
    protected override void OnPaint(PaintEventArgs e)
    {
        if (!Vazia || Width < 1 || Height < 1) return;
        if (fundo == null)
        {
            using var b = new System.Drawing.Drawing2D.LinearGradientBrush(ClientRectangle, Color.FromArgb(38, 70, 120), Color.FromArgb(12, 20, 38), 60f);
            e.Graphics.FillRectangle(b, ClientRectangle);
            return;
        }
        // Cobre a janela toda, cortando a sobra; uma borda a mais evita a beirada clara do redimensionamento.
        float k = Math.Max((Width + 8f) / fundo.Width, (Height + 8f) / fundo.Height), l = fundo.Width * k, a = fundo.Height * k;
        e.Graphics.InterpolationMode = System.Drawing.Drawing2D.InterpolationMode.HighQualityBilinear;
        e.Graphics.DrawImage(fundo, (Width - l) / 2, (Height - a) / 2, l, a);
    }
    public AreaVideo() { SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.UserPaint | ControlStyles.Opaque | ControlStyles.Selectable, true); }
    protected override void WndProc(ref Message m)
    {
        if (m.Msg == 0x0020 && CursorMac != IntPtr.Zero && ((long)m.LParam & 0xFFFF) == 1) { SetCursor(CursorMac); m.Result = 1; return; }
        if (m.Msg == 0x020E) { RodaHorizontal?.Invoke((short)((long)m.WParam >> 16)); return; }
        base.WndProc(ref m);
    }
}

/// A tela do Mac.
sealed class TelaSessao : Form
{
    Conexao? con;
    readonly Maquina maquina;
    readonly Func<Task<Conexao>>? religar;
    readonly Action? guardar;
    readonly Size pedida; // a resolucao que o Mac deveria criar; vazio = a que ele ja usa
    readonly double vezes; // escala: quantas vezes maior tudo aparece
    int refeitas;
    readonly PainelArquivos avisoRede = new(), avisoEntrada = new();
    bool chegouImagem;
    bool religando;
    readonly AreaVideo area = new() { Dock = DockStyle.Fill };
    readonly Barra barra;
    readonly System.Windows.Forms.Timer relogio = new() { Interval = 100 };
    readonly string nome;
    readonly string? arquivoTeste;
    Video? video;
    Teclado? teclado;
    string? textoAtual;
    readonly Som? som;
    Arquivos? arquivos;
    readonly PainelArquivos painel = new();
    uint copiaTratada, copiaEnviada; // numero da copia do Windows que o Mac ja tem, e da que esta indo
    uint copiaAdiada; // a que ja existia ao conectar, ou grande demais: so vai com Ctrl+V
    bool lendoCopia, colarAoChegar;
    bool peloMenu; // quem pediu foi o "Colar" de um menu do Mac: la mesmo o clique e solto quando a copia chega
    long ultimoAndamento;
    Rede rede = new();
    int Mbps => maquina.MaxMbps > 0 ? maquina.MaxMbps : rede.Mbps;
    bool cheia, ajustada;
    readonly bool abriuCheia; // ai o botao de maximizar volta para a tela cheia, como no RDP
    long mostrarBarraAte;
    Size telaMac;
    readonly Size escolhida; // vazio = resolucao do Mac
    IntPtr cursorMac;
    public string Motivo { get; private set; } = "";

    public TelaSessao(Conexao? con, string nome, string? arquivoTeste, Maquina? maquina = null, Func<Task<Conexao>>? religar = null, Action? guardar = null, Size pedida = default, double vezes = 1)
    {
        this.maquina = maquina ?? new Maquina(); this.religar = religar; this.guardar = guardar; this.pedida = pedida; this.vezes = vezes;
        som = this.maquina.Som ? new Som() : null;
        this.con = con; this.nome = nome; this.arquivoTeste = arquivoTeste;
        Text = $"{nome} - {Program.NomeCurto}";
        Icon = Program.Icone;
        if (this.maquina.Janela.Split('x') is [var l, var a] && int.TryParse(l, out var li) && int.TryParse(a, out var ai)) escolhida = new Size(li, ai);
        BackColor = Color.Black;
        ClientSize = new Size(1280, 720);
        StartPosition = FormStartPosition.CenterScreen;
        Controls.Add(area);
        barra = new Barra(nome, () => WindowState = FormWindowState.Minimized, () => TelaCheia(!cheia), Close, () => this.maquina.MaxMbps, MudarQualidade);
        relogio.Tick += (_, _) => Atualizar();
        abriuCheia = this.maquina.TelaCheia || this.maquina.Janela == Maquina.ComoMinhaTela || escolhida == Screen.FromPoint(MousePosition).Bounds.Size;
        if (abriuCheia) Shown += (_, _) => TelaCheia(true);
    }

    protected override void OnLoad(EventArgs e)
    {
        base.OnLoad(e);
        video = new Video(area.Handle, area.ClientSize.Width, area.ClientSize.Height);
        video.AoFalhar = m => Encerrar(m);
        video.AoConsumir = () => con?.Recebido();
        video.AoPerder = () => con?.PedirChave();
        area.SizeChanged += (_, _) => video.MudarJanela(area.ClientSize.Width, area.ClientSize.Height);
        relogio.Start();
        if (con == null) { Testar(); return; }

        teclado = new Teclado((c, d) => con?.Tecla(c, d), (c, t) => con?.Letra(c, t)) { AntesDeColar = SegurarColar, AoAlternarTela = () => NaTela(() => TelaCheia(!cheia)) };
        AcertarTeclas();
        area.MouseMove += (_, m) => { var (x, y) = Posicao(m); con?.Mover(x, y); };
        area.MouseDown += (_, m) => Clique(m, true);
        area.MouseUp += (_, m) => Clique(m, false);
        area.MouseWheel += (_, m) => con?.Roda(0, (short)(m.Delta / 2));
        area.RodaHorizontal += d => con?.Roda((short)(-d / 2), 0);
        try { textoAtual = Clipboard.GetText(); } catch (ExternalException) { }
        copiaAdiada = GetClipboardSequenceNumber();
        Activated += (_, _) => AdiantarCopia();
        ouvindoCopias = true;
        AddClipboardFormatListener(Handle);
        MenuDaJanela();
        Ligar(con);
        AvisarEntrada();
    }

    /// O Mac segura a imagem enquanto destrava a tela: aqui fica o aviso, em vez de a janela parecer travada.
    async void AvisarEntrada()
    {
        await Task.Delay(200);
        void Por() { if (!chegouImagem && !IsDisposed && !religando) avisoEntrada.Mostrar(this, T("Abrindo a mesa do Mac..."), null, null, titulo: T("Conectando")); }
        SizeChanged += (_, _) => Por(); Move += (_, _) => Por(); // continua no centro
        Por();
    }

    /// Prende os eventos de uma conexao, seja a primeira ou uma refeita.
    void Ligar(Conexao c)
    {
        con = c;
        // Enquanto nenhuma imagem desta conexao apareceu, da para trocar de conexao sem ninguem notar. Tudo aqui roda na linha da rede.
        bool valeu = false, larguei = false; Size veio = default;
        bool Errada() => !valeu && religar != null && refeitas < 2 && !pedida.IsEmpty && !veio.IsEmpty && veio != pedida;
        void Mudar() { var v = veio; video!.MudarTela(v.Width, v.Height); NaTela(() => TamanhoDoMac(v.Width, v.Height)); }
        c.AoMudarTela += (l, a) => { veio = new Size(l, a); if (!Errada()) Mudar(); };
        c.AoReceberQuadro += q =>
        {
            if (larguei) return;
            if (Errada()) { larguei = true; NaTela(() => Refazer(c, veio)); return; }
            if (!valeu) { valeu = true; if (veio == pedida) refeitas = 0; }
            video!.Quadro(q);
            if (!chegouImagem) { chegouImagem = true; NaTela(() => { avisoEntrada.Hide(); area.Vazia = false; }); }
        };
        c.AoReceberFundo += d => NaTela(() => { if (area.Vazia) area.PorFundo(d); });
        c.AoReceberTexto += t => NaTela(() => ReceberTexto(t));
        c.AoMudarCursor += (x, y, png) => NaTela(() => MudarCursor(x, y, png));
        c.AoCair += (motivo, definitivo) => NaTela(() => { if (c == con) Caiu(motivo, definitivo); });
        c.AoMedir += ms => NaTela(() => { if (c == con && !religando) Mediu(ms); });
        if (som != null) c.AoReceberSom += som.Tocar;
        colarAoChegar = peloMenu = false;
        LigarArquivos();
        c.Iniciar();
        if (pausado) c.Pausar(true);
        if (maquina.MaxMbps == 0 && rede.Mbps != Rede.Inicial) c.Qualidade(rede.Mbps); // reconectou: continua de onde estava
    }

    /// O Mac nao conseguiu criar a tela na medida pedida e mandou a do monitor dele, que aqui ficaria com faixas pretas.
    /// Acontece quando o monitor do Mac estava dormindo: a tela da conexao anterior so some depois que ele acorda. Na segunda vez da certo.
    async void Refazer(Conexao c, Size veio)
    {
        if (c != con || religando || IsDisposed) return;
        religando = true; refeitas++;
        Registro.Escrever($"tela veio {veio.Width}x{veio.Height} em vez de {pedida.Width}x{pedida.Height}: conectando de novo");
        arquivos?.Dispose();
        c.Dispose(); // sem despedida: assim o Mac nao bloqueia no meio
        try
        {
            await Task.Delay(300);
            var n = await religar!();
            if (IsDisposed) { n.Largar(); return; }
            religando = false;
            Ligar(n);
        }
        catch (Recusado e) { if (!IsDisposed) { Motivo = e.Message; Close(); } }
        catch (Exception e) { religando = false; if (!IsDisposed) Caiu(e.Message, false); }
    }

    async void Caiu(string motivo, bool definitivo)
    {
        if (definitivo || religar == null) { Motivo = motivo; Close(); return; }
        if (religando) return;
        religando = true;
        painel.Hide();
        arquivos?.Dispose();
        var limite = DateTime.Now.AddMinutes(15);
        for (int vez = 0; !IsDisposed && DateTime.Now < limite; vez++)
        {
            avisoEntrada.Hide();
            avisoRede.Mostrar(this, T("Tentando reconectar ao Mac. Assim que a rede voltar, você continua de onde parou."), T("Fechar"), Close, titulo: T("Conexão perdida"));
            try
            {
                var c = await religar();
                if (IsDisposed) { c.Largar(); return; }
                religando = false;
                avisoRede.Hide();
                Ligar(c);
                Registro.Escrever($"reconectado na tentativa {vez + 1}");
                return;
            }
            catch (Recusado e) { if (!IsDisposed) { Motivo = e.Message; Close(); } return; }
            catch (Exception) { }
            await Task.Delay(vez < 5 ? 1000 : 4000);
        }
        if (!IsDisposed) { Motivo = motivo; Close(); }
    }

    bool pausado;
    protected override void OnSizeChanged(EventArgs e)
    {
        base.OnSizeChanged(e);
        bool agora = WindowState == FormWindowState.Minimized;
        if (agora == pausado) return;
        pausado = agora;
        con?.Pausar(agora);
    }

    void MudarQualidade(int mbps)
    {
        maquina.MaxMbps = mbps;
        guardar?.Invoke();
        if (mbps == 0) rede = new Rede();
        con?.Qualidade(Mbps);
    }

    void Mediu(int ms)
    {
        bool mudou = rede.Medir(ms, Environment.TickCount64 - Interlocked.Read(ref ultimoAndamento) < 2000);
        barra.MostrarSinal(rede.Sinal);
        if (!mudou || maquina.MaxMbps != 0) return;
        Registro.Escrever($"automatica: {rede.Mbps}M (atraso {ms}ms)");
        con?.Qualidade(rede.Mbps);
    }

    /// Em janela, as mesmas opcoes da barrinha ficam no menu do icone, no canto do titulo.
    void MenuDaJanela()
    {
        var h = GetSystemMenu(Handle, false);
        AppendMenu(h, 0x800, 0, null);
        AppendMenu(h, 0, 0x1000, T("Tela cheia") + "\tCtrl+Alt+Enter");
        for (int i = 0; i < Maquina.Qualidades.Length; i++) AppendMenu(h, 0, (nuint)(0x1010 + i * 16), T("Qualidade:") + " " + T(Maquina.Qualidades[i].Nome));
    }

    protected override void OnActivated(EventArgs e) { base.OnActivated(e); if (teclado != null) teclado.Ativo = true; }
    protected override void OnDeactivate(EventArgs e) { base.OnDeactivate(e); if (teclado != null) teclado.Ativo = false; }

    void NaTela(Action a) { try { if (!IsDisposed) BeginInvoke(a); } catch (InvalidOperationException) { } }
    void Encerrar(string motivo) => NaTela(() => { Motivo = motivo; Close(); });

    (ushort, ushort) Posicao(MouseEventArgs m)
    {
        var r = video!.AreaAtual;
        static ushort E(int v, int ini, int tam) => (ushort)(Math.Clamp((v - ini) / (double)Math.Max(1, tam - 1), 0, 1) * 65535);
        return (E(m.X, r.X, r.Width), E(m.Y, r.Y, r.Height));
    }

    void Clique(MouseEventArgs m, bool apertou)
    {
        int b = m.Button switch { MouseButtons.Left => 0, MouseButtons.Right => 1, MouseButtons.Middle => 2, MouseButtons.XButton1 => 3, MouseButtons.XButton2 => 4, _ => -1 };
        if (b < 0) return;
        var (x, y) = Posicao(m);
        con?.Botao((byte)b, apertou, x, y);
    }

    void AcertarTeclas()
    {
        if (teclado != null) teclado.AtalhosNoWindows = maquina.Teclas == Atalhos.NesteComputador || maquina.Teclas == Atalhos.SoEmTelaCheia && !cheia;
    }

    void TelaCheia(bool ligar)
    {
        cheia = ligar;
        AcertarTeclas();
        if (ligar)
        {
            WindowState = FormWindowState.Normal;
            FormBorderStyle = FormBorderStyle.None;
            Bounds = Screen.FromControl(this).Bounds;
            mostrarBarraAte = Environment.TickCount64 + 3000; // como no RDP: aparece um pouco e se recolhe
        }
        else
        {
            barra.Hide();
            FormBorderStyle = FormBorderStyle.Sizable;
            Ajustar();
        }
    }

    /// Na primeira imagem, a janela abre no tamanho escolhido ou na resolucao exata do Mac (um pixel para cada pixel).
    void TamanhoDoMac(int l, int a)
    {
        bool mudou = telaMac != new Size(l, a);
        telaMac = new Size(l, a);
        if ((!ajustada || mudou) && !cheia && WindowState == FormWindowState.Normal) Ajustar();
        ajustada = true;
    }

    void Ajustar()
    {
        var a = Screen.FromControl(this).WorkingArea;
        var borda = Size - ClientSize;
        var quer = !escolhida.IsEmpty ? escolhida : telaMac.IsEmpty ? new Size(1280, 720) : vezes > 1 && telaMac == pedida ? (telaMac * (float)(vezes / 2)).ToSize() : telaMac;
        double e = Math.Min(1, Math.Min((a.Width - borda.Width) / (double)quer.Width, (a.Height - borda.Height) / (double)quer.Height));
        ClientSize = new Size((int)(quer.Width * e), (int)(quer.Height * e));
        Location = new Point(a.X + (a.Width - Width) / 2, a.Y + (a.Height - Height) / 2);
    }

    void MudarCursor(int x, int y, byte[] png)
    {
        try
        {
            using var lido = new Bitmap(new MemoryStream(png));
            // O Mac manda o cursor em 100%: cresce junto com o resto.
            using var img = vezes > 1 ? new Bitmap((int)Math.Round(lido.Width * vezes), (int)Math.Round(lido.Height * vezes)) : new Bitmap(lido);
            if (vezes > 1)
            {
                using var g = Graphics.FromImage(img);
                g.InterpolationMode = System.Drawing.Drawing2D.InterpolationMode.HighQualityBicubic; g.PixelOffsetMode = System.Drawing.Drawing2D.PixelOffsetMode.HighQuality;
                g.DrawImage(lido, 0, 0, img.Width, img.Height);
                x = (int)Math.Round(x * vezes); y = (int)Math.Round(y * vezes);
            }
            var h = img.GetHicon();
            GetIconInfo(h, out var ii);
            ii.fIcon = false; ii.x = x; ii.y = y;
            var novo = CreateIconIndirect(ref ii);
            DeleteObject(ii.mascara); DeleteObject(ii.cor); DestroyIcon(h);
            if (novo == IntPtr.Zero) return;
            area.CursorMac = novo;
            if (area.ClientRectangle.Contains(area.PointToClient(MousePosition)) && ActiveForm == this) AreaVideo.SetCursor(novo);
            Registro.Escrever($"cursor {img.Width}x{img.Height}");
            if (cursorMac != IntPtr.Zero) DestroyIcon(cursorMac);
            cursorMac = novo;
        }
        catch (Exception e) when (e is ArgumentException or ExternalException) { Registro.Escrever("cursor: " + e.Message); }
    }

    void Atualizar()
    {
        if (barra.Fixa && cheia && barra.Visible && WindowState != FormWindowState.Minimized) return;
        if (!cheia || WindowState == FormWindowState.Minimized || ActiveForm != this) { if (barra.Visible && !barra.MenuAberto && !barra.Bounds.Contains(MousePosition)) barra.Hide(); return; }
        var p = MousePosition;
        bool topo = p.Y <= Top + 1 && Math.Abs(p.X - (Left + Width / 2)) < Width / 4;
        bool chamada = topo || barra.Fixa || Environment.TickCount64 < mostrarBarraAte;
        if (chamada && !barra.Visible)
        {
            barra.Aparecer(this, Bounds);
        }
        else if (!chamada && barra.Visible && !barra.MenuAberto && !Rectangle.Inflate(barra.Bounds, 40, 40).Contains(p)) barra.Hide();
    }

    void LigarArquivos()
    {
        var arquivos = this.arquivos = new Arquivos(con!);
        con!.AoColarPeloMenu += () => NaTela(ColarPeloMenu);
        arquivos.AoFalhar += m => NaTela(() => { Desistir(); if (copiaTratada != copiaEnviada) copiaAdiada = copiaEnviada; Registro.Escrever(m); painel.Mostrar(this, m, null, null, segundos: 8); });
        arquivos.AoAndar += (t, feito, total) =>
        {
            long agora = Environment.TickCount64;
            if (agora - Interlocked.Read(ref ultimoAndamento) < 150) return;
            Interlocked.Exchange(ref ultimoAndamento, agora);
            if (t == "" || !colarAoChegar) return; // como no RDP: so aparece quando alguem esta esperando para colar
            NaTela(() => { if (colarAoChegar) painel.Mostrar(this, T("{0} de {1}", PainelArquivos.Tamanho(feito), PainelArquivos.Tamanho(total)), T("Cancelar"), () => { Desistir(); copiaAdiada = copiaEnviada; arquivos.Cancelar(); painel.Hide(); }, (int)(feito * 1000 / Math.Max(1, total)), titulo: t); });
        };
        arquivos.AoChegarNoMac += () => NaTela(() =>
        {
            copiaTratada = copiaEnviada;
            painel.Hide();
            Registro.Escrever("copia: entregue ao Mac");
            if (GetClipboardSequenceNumber() != copiaEnviada && !lendoCopia) // ja copiaram outra coisa
            {
                if (IsClipboardFormatAvailable(13) && textoAtual is { } t) con?.Texto(t.Replace("\r\n", "\n")); else AdiantarCopia();
                if (lendoCopia) return; // a nova ja esta indo, e cola quando chegar
            }
            if (colarAoChegar) ColarNoMac(); // agora sim
        });
        arquivos.AoOferecer += l => NaTela(() =>
        {
            if (!maquina.Copiar) return;
            copiaTratada = GetClipboardSequenceNumber(); // o que vale agora e o que copiaram no Mac
            // Pouca coisa vem ja, e cola ate em programas que so aceitam arquivos prontos. O resto vem quando colarem, com a janela de copia do Windows.
            if (!arquivos.Colando && (l.imagem || l.Total <= (Mbps <= 6 ? 3 : 20) * 1024L * 1024)) { arquivos.Baixar(); return; }
            try { if (arquivos.Prometer() is > 0 and var n) copiaTratada = n; } catch (IOException e) { painel.Mostrar(this, T("Falha ao copiar:") + " " + e.Message, null, null, segundos: 8); }
        });
        arquivos.AoChegarNoWindows += (c, imagem) => NaTela(() =>
        {
            if (imagem)
            {
                try { Imagens.Colocar(File.ReadAllBytes(c[0])); copiaTratada = GetClipboardSequenceNumber(); }
                catch (Exception e) when (e is ExternalException or IOException or ArgumentException or OutOfMemoryException) { Registro.Escrever("imagem do Mac: " + e.Message); painel.Hide(); }
                return;
            }
            var lista = new System.Collections.Specialized.StringCollection();
            lista.AddRange(c.ToArray());
            try { Clipboard.SetFileDropList(lista); copiaTratada = GetClipboardSequenceNumber(); } catch (ExternalException) { }
        });
    }

    /// Roda dentro do gancho do teclado: so decide, e deixa o envio para depois.
    bool SegurarColar()
    {
        if (religando) return true;
        if (!maquina.Copiar) return false; // cola o que estiver copiado no proprio Mac
        if (arquivos!.Enviando || lendoCopia) { colarAoChegar = true; return true; } // ja esta indo: cola assim que chegar
        // Olha o que esta copiado agora, em vez de confiar no aviso do Windows na hora do Ctrl+C.
        uint copia = GetClipboardSequenceNumber();
        if (copia == copiaTratada || !Imagens.Copiada() && !IsClipboardFormatAvailable(15)) return false;
        colarAoChegar = lendoCopia = true;
        NaTela(() => MandarCopia(copia));
        return true;
    }

    void Desistir()
    {
        colarAoChegar = false;
        if (peloMenu) con?.SoltarMenu();
        peloMenu = false;
    }

    /// Clicaram em "Colar" num menu do Mac, que segurou o clique: manda a copia, e ele solta quando chegar.
    void ColarPeloMenu()
    {
        if (religando) return; // a conexao nova ja solta
        peloMenu = true;
        uint copia = GetClipboardSequenceNumber();
        if (arquivos is { Enviando: true } || lendoCopia) { colarAoChegar = true; return; }
        if (!maquina.Copiar || copia == copiaTratada || !Imagens.Copiada() && !IsClipboardFormatAvailable(15)) { Desistir(); return; }
        colarAoChegar = lendoCopia = true;
        MandarCopia(copia);
    }

    void ColarNoMac()
    {
        colarAoChegar = false;
        if (peloMenu) { peloMenu = false; return; }
        if (con is not { } k) return;
        k.Tecla(55, true); k.Tecla(9, true); k.Tecla(9, false); k.Tecla(55, false);
    }

    /// Copiaram arquivos ou imagem e voltaram para esta janela: manda ja, para o "Colar" dos menus do Mac tambem funcionar.
    void AdiantarCopia()
    {
        if (!maquina.Copiar || religando || !chegouImagem || arquivos == null || lendoCopia || ActiveForm != this) return;
        uint copia = GetClipboardSequenceNumber();
        if (copia == copiaTratada || copia == copiaAdiada || arquivos.Enviando && copia == copiaEnviada) return;
        if (!Imagens.Copiada() && !IsClipboardFormatAvailable(15)) return;
        lendoCopia = true;
        MandarCopia(copia);
    }

    long LimiteDireto => (Mbps <= 6 ? 3 : 25) * 1024L * 1024;

    async void MandarCopia(uint copia)
    {
        try
        {
            if (arquivos is { Enviando: true } a) // copiaram outra coisa no meio do caminho
            {
                a.Cancelar();
                for (int vez = 0; vez < 40 && a.Enviando; vez++) await Task.Delay(25);
            }
            bool imagem = Imagens.Copiada(), leu = false;
            Func<byte[]>? ler = null; List<string> c = [];
            for (int vez = 0; !leu && vez < 10; vez++) // outro programa pode estar com a copia aberta
            {
                try { if (imagem) ler = Imagens.Ler(); else c = [.. Clipboard.GetFileDropList().Cast<string>()]; leu = true; } catch (ExternalException) { await Task.Delay(50); }
            }
            if (IsDisposed || arquivos == null || religando) return;
            if (!leu || imagem && ler == null)
            {
                Registro.Escrever($"copia nao lida: imagem={imagem} leu={leu}");
                if (colarAoChegar) painel.Mostrar(this, T("Outro programa está usando a cópia. Aperte Ctrl+V de novo."), null, null, segundos: 6);
                Desistir();
                return;
            }
            // Vieram do proprio Mac: la ja estao copiados.
            if (!imagem && (c.Count == 0 || c[0].StartsWith(Arquivos.Raiz, StringComparison.OrdinalIgnoreCase))) { copiaTratada = copia; if (peloMenu) Desistir(); else if (colarAoChegar) ColarNoMac(); return; }
            if (colarAoChegar) painel.Mostrar(this, T("Preparando a cópia para o Mac..."), null, null, titulo: T("Enviando para o Mac"));
            if (imagem)
            {
                var arq = Path.Combine(Arquivos.Raiz, Guid.NewGuid().ToString("N"), T("Imagem") + ".png");
                await Task.Run(() => { var b = ler!(); Directory.CreateDirectory(Path.GetDirectoryName(arq)!); File.WriteAllBytes(arq, b); });
                c = [arq];
            }
            long limite = LimiteDireto, tam = await Task.Run(() => Arquivos.Tamanho(c, limite));
            if (IsDisposed || arquivos == null || religando) return;
            if (tam > limite && !colarAoChegar)
            {
                // Copiar so marca: a grande vai quando colarem, com Ctrl+V ou pelo menu do Mac.
                copiaAdiada = copia;
                if (copia == GetClipboardSequenceNumber()) con?.AvisarCopia();
                Registro.Escrever("copia: grande, espera colarem");
                return;
            }
            Registro.Escrever($"copia: enviando {(imagem ? "imagem" : c.Count + " item(ns)")}, {(colarAoChegar ? "para colar" : "adiantada")}");
            copiaEnviada = copia;
            arquivos.Enviar(c, imagem);
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException or ExternalException)
        {
            Registro.Escrever("copia: " + e.Message);
            if (colarAoChegar) painel.Mostrar(this, T("Falha ao copiar:") + " " + e.Message, null, null, segundos: 8);
            Desistir(); copiaAdiada = copia;
        }
        finally { lendoCopia = false; }
    }

    bool ouvindoCopias;
    /// Se o Windows recriar a janela, o aviso de copia precisa ser pedido de novo.
    protected override void OnHandleCreated(EventArgs e) { base.OnHandleCreated(e); Tema.Janela(this, false); foreach (var marca in new[] { maquina.Endereco, maquina.Identidade }) if (marca != "") Recentes.Marcar(this, marca); if (ouvindoCopias) AddClipboardFormatListener(Handle); }

    async void TextoCopiado()
    {
        if (!maquina.Copiar) return;
        for (int vez = 0; vez < 10 && !IsDisposed; vez++)
        {
            try
            {
                if (IsClipboardFormatAvailable(15)) { textoAtual = null; AdiantarCopia(); return; }
                if (Imagens.Copiada()) { textoAtual = null; AdiantarCopia(); return; }
                // Gerenciadores de senha marcam o que nao deve ser espalhado.
                if (!Clipboard.ContainsText() || (Clipboard.GetDataObject()?.GetDataPresent("ExcludeClipboardContentFromMonitorProcessing") ?? false)) return;
                var t = Clipboard.GetText();
                if (t != "" && t != textoAtual && t.Length < 1_500_000) { textoAtual = t; if (arquivos is { Enviando: true } a) { Desistir(); a.Cancelar(); painel.Hide(); } con?.Texto(t.Replace("\r\n", "\n")); }
                return;
            }
            catch (ExternalException) { await Task.Delay(50); }
        }
    }

    /// O Mac quebra a linha so com \n, e alguns programas do Windows juntariam tudo.
    public static string LinhasDoWindows(string t) => t.Replace("\r\n", "\n").Replace("\n", "\r\n");

    void ReceberTexto(string t)
    {
        t = LinhasDoWindows(t);
        if (!maquina.Copiar || t == "" || t == textoAtual) return;
        textoAtual = t;
        try { Clipboard.SetText(t); } catch (ExternalException) { }
    }

    protected override void WndProc(ref Message m)
    {
        if (m.Msg == 0x0112) // menu do titulo
        {
            int op = (int)m.WParam & 0xFFF0;
            if (op == 0x1000 || op == 0xF030 && abriuCheia) { TelaCheia(true); return; } // 0xF030 = maximizar, ou dois cliques no titulo
            if (op >= 0x1010 && op < 0x1010 + Maquina.Qualidades.Length * 16) { MudarQualidade(Maquina.Qualidades[(op - 0x1010) / 16].Mbps); return; }
        }
        if (m.Msg == 0x031D && con != null) TextoCopiado(); // copiaram algo no Windows
        base.WndProc(ref m);
    }

    protected override void OnFormClosed(FormClosedEventArgs e)
    {
        relogio.Stop();
        RemoveClipboardFormatListener(Handle);
        teclado?.Dispose();
        Hide(); // a despedida pode levar um instante no meio de uma copia
        con?.Despedir();
        con?.Dispose();
        video?.Dispose();
        barra.Dispose();
        arquivos?.Dispose();
        painel.Dispose();
        avisoRede.Dispose();
        avisoEntrada.Dispose();
        som?.Dispose();
        base.OnFormClosed(e);
        if (cursorMac != IntPtr.Zero) DestroyIcon(cursorMac);
    }

    /// Toca um arquivo .h265 local, para conferir descompressao, cores e desenho sem o Mac.
    void Testar()
    {
        video!.MudarTela(1920, 1080);
        var d = File.ReadAllBytes(arquivoTeste!);
        var quadros = new List<byte[]>();
        int ini = 0;
        bool temImagem = false, chave = false;
        for (int i = 0; i + 5 < d.Length; i++)
        {
            if (d[i] != 0 || d[i + 1] != 0 || d[i + 2] != 1) continue;
            int tipo = (d[i + 3] >> 1) & 63, corte = i > 0 && d[i - 1] == 0 ? i - 1 : i;
            bool imagem = tipo < 32, comeca = !imagem || (d[i + 5] & 0x80) != 0;
            if (temImagem && comeca) { quadros.Add([(byte)(chave ? 1 : 0), .. d[ini..corte]]); ini = corte; temImagem = chave = false; }
            if (imagem) { temImagem = true; chave |= tipo is >= 16 and <= 21; }
            i += 3;
        }
        quadros.Add([(byte)(chave ? 1 : 0), .. d[ini..]]);
        new Thread(() =>
        {
            foreach (var q in quadros) { video.Quadro(q); Thread.Sleep(16); }
            Thread.Sleep(500);
            Registro.Escrever($"teste: {quadros.Count} quadros, {video.Descomprimidos} descomprimidos, {video.Mostrados} mostrados");
        }) { IsBackground = true }.Start();
    }

    [StructLayout(LayoutKind.Sequential)] struct IconInfo { public bool fIcon; public int x, y; public IntPtr mascara, cor; }
    [DllImport("user32.dll")] static extern IntPtr GetSystemMenu(IntPtr h, bool voltar);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern bool AppendMenu(IntPtr m, uint f, nuint id, string? t);
    [DllImport("user32.dll")] static extern bool GetIconInfo(IntPtr h, out IconInfo i);
    [DllImport("user32.dll")] static extern IntPtr CreateIconIndirect(ref IconInfo i);
    [DllImport("user32.dll")] static extern bool DestroyIcon(IntPtr h);
    [DllImport("gdi32.dll")] static extern bool DeleteObject(IntPtr h);
    [DllImport("user32.dll")] static extern uint GetClipboardSequenceNumber();
    [DllImport("user32.dll")] static extern bool IsClipboardFormatAvailable(uint formato);
    [DllImport("user32.dll")] static extern bool AddClipboardFormatListener(IntPtr h);
    [DllImport("user32.dll")] static extern bool RemoveClipboardFormatListener(IntPtr h);
}
