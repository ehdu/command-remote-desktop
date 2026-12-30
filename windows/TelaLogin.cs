using System.Security.Cryptography;
using System.Text;
using System.Text.Json;

namespace CommandRemoteDesktop;

/// Para onde vao Alt+Tab, a tecla Windows e companhia.
enum Atalhos { NoMac, NesteComputador, SoEmTelaCheia }

/// O que fica guardado de cada Mac.
sealed class Maquina
{
    public string Endereco { get; set; } = "";
    public string Nome { get; set; } = ""; // como a pessoa chama este Mac; vazio = mostra o endereco
    public string Identidade { get; set; } = ""; // impressao do certificado do Mac, conferida pela pessoa na primeira vez
    public string Usuario { get; set; } = "";
    public string Senha { get; set; } = ""; // cifrada pelo Windows (DPAPI): so abre nesta conta e nesta maquina
    public bool TelaCheia { get; set; }
    public string Janela { get; set; } = ""; // "1600x900" = o Mac passa a usar essa; vazio = deixa a que ele ja usa
    public int Escala { get; set; } // em %, como no Windows; 0 = a mesma do Windows
    public int MaxMbps { get; set; } // 0 = automatica
    public bool Som { get; set; } = true;
    public bool Copiar { get; set; } = true;
    public Atalhos Teclas { get; set; } = Atalhos.NoMac;
    public bool Bloquear { get; set; } = true;
    public int Tolerancia { get; set; } = 60; // segundos que o Mac espera aberto quando a rede cai; 0 = bloqueia ja
    public bool ApagarMonitor { get; set; } = true;
    public bool ForaDosRecentes { get; set; } // tirado da lista da barra de tarefas; volta quando conectar de novo

    public string Titulo() => Nome != "" ? Nome : Endereco;
    public string NaLista() => Nome != "" ? $"{Endereco} ({Nome})" : Endereco;

    /// O Mac cria uma tela virtual do tamanho deste monitor.
    public const string ComoMinhaTela = "tela";
    public static readonly (string Nome, int Mbps)[] Qualidades = [("Automática", 0), ("Máxima (rede de casa)", 80), ("Equilibrada (Wi-Fi de fora)", 25), ("Economia de dados (4G/5G)", 6)];

    /// Para tudo aparecer maior e nitido, o Mac desenha em Retina (o dobro de pontos) numa mesa menor, e aqui a imagem e reduzida ate caber.
    /// Devolve os pontos que o Mac vai mandar e quantas vezes maior tudo fica. Os limites sao os do Command Remote Desktop.
    public static (Size Pontos, bool Retina, double Vezes) Medida(Size tela, int escala)
    {
        if (escala <= 100) return (new Size(tela.Width & ~1, tela.Height & ~1), false, 1);
        double l = tela.Width * 200.0 / escala, a = tela.Height * 200.0 / escala;
        double k = Math.Min(1, Math.Min(5120 / l, 2880 / a));
        k = Math.Max(k, Math.Max(800 / l, 600 / a));
        var p = new Size((int)(l * k + 0.01) & ~3, (int)(a * k + 0.01) & ~3);
        return (p, true, 2.0 * tela.Width / p.Width);
    }

    public string AbrirSenha()
    {
        try { return Senha == "" ? "" : Encoding.UTF8.GetString(ProtectedData.Unprotect(Convert.FromBase64String(Senha), null, DataProtectionScope.CurrentUser)); }
        catch (Exception) { return ""; }
    }
    public void GuardarSenha(string s) =>
        Senha = s == "" ? "" : Convert.ToBase64String(ProtectedData.Protect(Encoding.UTF8.GetBytes(s), null, DataProtectionScope.CurrentUser));
}

sealed class Config
{
    public List<Maquina> Maquinas { get; set; } = []; // a mais recente primeiro
    public ModoTema Tema { get; set; }
    public bool AvisarVersao { get; set; } = true;
    public DateTime VersaoConsultada { get; set; } // quando se perguntou ao GitHub pela ultima vez
    public string VersaoVista { get; set; } = "";
    static string Arquivo => Path.Combine(Registro.Pasta, "config.json");
    static string Reserva => Arquivo + ".reserva"; // igual ao principal, para quando ele estragar
    static string Danificado => Arquivo + ".danificado";
    bool naoLida; // o arquivo existe e nao abriu: gravar por cima apagaria os Macs guardados
    static string Antigo => Path.Combine(Path.GetDirectoryName(Registro.Pasta)!, "MacRemoto", "config.json");

    public static Config Ler()
    {
        // Na primeira abertura, traz os Macs de quem ja usava o Mesa Remota.
        foreach (var arq in new[] { Arquivo, Reserva, Antigo })
        {
            try
            {
                if (Abrir(arq) is not { } c) continue;
                if (arq == Reserva) Registro.Escrever("config: lida da reserva");
                return c;
            }
            catch (Exception e) when (e is IOException or UnauthorizedAccessException) { Registro.Escrever("config: " + e.Message); return new() { naoLida = true }; }
            catch (JsonException e)
            {
                Registro.Escrever($"config: {Path.GetFileName(arq)} danificado: {e.Message}");
                try { if (arq == Arquivo) File.Copy(arq, Danificado, true); } catch (Exception x) when (x is IOException or UnauthorizedAccessException) { }
            }
        }
        return new();
    }

    /// O arquivo estragado fica para recuperacao, mas pode ter a senha (cifrada) do Mac que a pessoa mandou remover.
    public static void EsquecerDanificado()
    {
        try { File.Delete(Danificado); } catch (Exception e) when (e is IOException or UnauthorizedAccessException) { Registro.Escrever("config: " + e.Message); }
    }

    /// null = nao existe. Outro programa (antivirus, copia de seguranca) pode estar com o arquivo aberto: insiste um pouco.
    static Config? Abrir(string arq)
    {
        string texto;
        for (int vez = 0; ; vez++)
        {
            try { texto = File.ReadAllText(arq); break; }
            catch (Exception e) when (e is FileNotFoundException or DirectoryNotFoundException) { return null; }
            catch (IOException) when (vez < 10) { Thread.Sleep(30); }
        }
        var c = JsonSerializer.Deserialize<Config>(texto);
        if (c?.Maquinas == null) throw new JsonException("sem conteudo");
        if (c.Maquinas.Count == 0) // formato antigo, com uma maquina so
        {
            var m = JsonSerializer.Deserialize<Maquina>(texto);
            if (m is { Endereco: not "" }) c.Maquinas.Add(m);
        }
        return c;
    }
    /// Grava ao lado e troca de uma vez: se faltar luz no meio, um dos dois arquivos esta inteiro.
    /// A reserva sai sempre igual, para nao guardar a senha de um Mac que a pessoa removeu.
    public void Gravar()
    {
        if (naoLida) { Registro.Escrever("config: nao gravada, porque a guardada nao abriu"); return; }
        try
        {
            Directory.CreateDirectory(Registro.Pasta);
            var d = JsonSerializer.SerializeToUtf8Bytes(this, new JsonSerializerOptions { WriteIndented = true });
            foreach (var arq in new[] { Arquivo, Reserva })
            {
                var novo = $"{arq}.{Environment.ProcessId}.novo";
                using (var f = File.Create(novo)) { f.Write(d); f.Flush(true); }
                for (int vez = 0; ; vez++)
                {
                    try { File.Move(novo, arq, true); break; }
                    catch (Exception e) when (e is IOException or UnauthorizedAccessException)
                    {
                        if (vez < 10) { Thread.Sleep(30); continue; }
                        File.Delete(novo);
                        throw;
                    }
                }
            }
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException) { Registro.Escrever("config: " + e.Message); }
    }
}

/// Janela inicial: abre compacta, como a Conexao de Area de Trabalho Remota, no visual do Windows 11.
sealed class TelaLogin : Form
{
    sealed record Opcao<T>(string Nome, T Valor) { public override string ToString() => Nome; }

    Config cfg = Config.Ler();
    readonly CampoWin endereco = new(), usuario = new(), senha = new(), apelido = new();
    readonly MarcaWin lembrar = new() { Text = T("Lembrar minha senha") };
    readonly ListaWin janela = new(), qualidade = new(), teclas = new(), tema = new(), escala = new(), bloquear = new();
    readonly ChaveWin cheia = new(), som = new(), copiar = new(), apagar = new(), avisarVersao = new();
    readonly BotaoWin esquecer = new() { Text = T("Remover este computador"), Jeito = Jeito.Sutil, Seta = "\uE74D", Desenho = 16, AccessibleDescription = T("Apaga o endereço, a senha e as opções salvas.") }, mostrar = new() { Jeito = Jeito.Sutil }, novidade = new() { Jeito = Jeito.Sutil, Visible = false }, conectar = new() { Text = T("Conectar"), Jeito = Jeito.Principal };
    readonly AvisoWin aviso = new() { Visible = false };
    readonly Panel rodape = new();
    readonly Label paraTodos = new() { Text = T("Estas duas opções valem para todos os Macs."), UseMnemonic = false };
    readonly CartaoWin logon = new();
    readonly (CampoWin Campo, Label Nome)[] campos;
    readonly (AbaWin Botao, Panel Pagina, CartaoWin[] Cartoes)[] abas;
    readonly Bitmap icone;
    Font fNormal = new("Segoe UI", 1), fPequena = new("Segoe UI", 1), fTitulo = new("Segoe UI", 1), fForte = new("Segoe UI", 1);
    readonly System.Windows.Forms.Timer faxina = new() { Interval = 600_000 }; // esta janela existe enquanto o app estiver aberto
    bool aberto;

    /// `direto`: o Mac escolhido no menu da barra de tarefas, para conectar sem perguntar nada.
    public TelaLogin(string? direto = null)
    {
        Tema.Modo = cfg.Tema;
        Text = Program.Nome;
        Icon = Program.Icone;
        using (var grande = new Icon(Program.Icone, 256, 256)) icone = grande.ToBitmap();
        AutoScaleMode = AutoScaleMode.None; // as medidas vem de Arrumar
        FormBorderStyle = FormBorderStyle.FixedSingle;
        MaximizeBox = false;
        StartPosition = FormStartPosition.CenterScreen;
        DoubleBuffered = true;

        senha.Caixa.UseSystemPasswordChar = true;
        apelido.Caixa.MaxLength = 40; apelido.Caixa.AccessibleName = T("Nome deste Mac");
        endereco.Caixa.AutoCompleteMode = AutoCompleteMode.Append; endereco.Caixa.AutoCompleteSource = AutoCompleteSource.CustomSource;
        campos = [.. new[] { (endereco, T("Computador")), (usuario, T("Usuário")), (senha, T("Senha")) }.Select(c => (c.Item1, new Label { Text = c.Item2 }))];
        foreach (var (c, n) in campos) { c.Caixa.AccessibleName = n.Text; logon.Controls.Add(n); logon.Controls.Add(c); }
        logon.Controls.Add(lembrar); logon.Controls.Add(esquecer);

        abas =
        [
            Aba(T("Geral"), logon, new("\uE8AC", T("Nome deste Mac"), T("Aparece junto do endereço."), apelido)),
            Aba(T("Exibição"), new("\uE7F4", T("Resolução"), T("Tamanho da tela do Mac."), janela),
                new("\uE8E9", T("Escala"), T("Tamanho das letras, menus e janelas."), escala),
                new("\uE740", T("Abrir em tela cheia"), T("A barra aparece ao levar o mouse ao topo."), cheia),
                new("\uE870", T("Qualidade"), T("De acordo com a sua internet."), qualidade)),
            Aba(T("Recursos Locais"), new("\uE765", T("Combinações de tecla"), T("Onde agem Alt+Tab e a tecla Windows."), teclas),
                new("\uE77F", T("Área de transferência"), T("Copiar textos, imagens e arquivos entre os dois."), copiar),
                new("\uE767", T("Som do Mac"), T("Ouvir o som do Mac neste computador."), som)),
            Aba(T("Privacidade"), new("\uE72E", T("Bloquear ao desconectar"), T("Fechar a janela bloqueia na hora."), bloquear),
                new("\uE7E8", T("Apagar o monitor do Mac"), T("Fica preto enquanto você usa daqui."), apagar)),
            Aba(T("Aplicativo"), new("\uE793", T("Tema do aplicativo"), T("Claro ou escuro."), tema),
                new("\uE895", T("Avisar de versão nova"), T("Pergunta ao GitHub uma vez por dia. Só avisa."), avisarVersao)),
        ];
        abas[^1].Pagina.Controls.Add(paraTodos);
        foreach (var a in abas) Controls.Add(a.Botao);
        foreach (var a in abas) Controls.Add(a.Pagina);
        rodape.Controls.Add(mostrar); rodape.Controls.Add(novidade); rodape.Controls.Add(conectar);
        rodape.Paint += (_, e) => { using var p = new Pen(Tema.Linha); e.Graphics.DrawLine(p, 0, 0, rodape.Width, 0); };
        Controls.Add(aviso); Controls.Add(rodape);
        AcceptButton = conectar;

        PreencherResolucoes();
        LocationChanged += (_, _) => PreencherResolucoes(); // foi para outro monitor
        foreach (var (nome, v) in new[] { ("No Mac", Atalhos.NoMac), ("Neste computador", Atalhos.NesteComputador), ("Apenas quando usar a tela inteira", Atalhos.SoEmTelaCheia) }) teclas.Items.Add(new Opcao<Atalhos>(T(nome), v));
        foreach (var (nome, s) in new[] { ("Sempre na hora", 0), ("Espera 1 min se a rede cair", 60), ("Espera 5 min se a rede cair", 300), ("Nunca bloquear", -1) }) bloquear.Items.Add(new Opcao<int>(T(nome), s));
        foreach (var (nome, mbps) in Maquina.Qualidades) qualidade.Items.Add(new Opcao<int>(T(nome), mbps));
        foreach (var (nome, v) in new[] { ("Igual ao Windows", ModoTema.Windows), ("Claro", ModoTema.Claro), ("Escuro", ModoTema.Escuro) }) tema.Items.Add(new Opcao<ModoTema>(T(nome), v));
        tema.SelectedItem = tema.Items.Cast<Opcao<ModoTema>>().FirstOrDefault(o => o.Valor == cfg.Tema) ?? tema.Items[0];
        tema.SelectedIndexChanged += (_, _) => { cfg = Config.Ler(); cfg.Tema = Tema.Modo = ((Opcao<ModoTema>)tema.SelectedItem!).Valor; cfg.Gravar(); };
        avisarVersao.Checked = cfg.AvisarVersao;
        avisarVersao.CheckedChanged += async (_, _) => { cfg = Config.Ler(); cfg.AvisarVersao = avisarVersao.Checked; cfg.Gravar(); await VerVersao(); };
        novidade.Click += (_, _) => Novidade.AbrirPagina();
        janela.SelectedIndexChanged += (_, _) =>
        {
            var v = (janela.SelectedItem as Opcao<string>)?.Valor;
            cheia.Enabled = v != Maquina.ComoMinhaTela;
            escala.Enabled = v != ""; // com a resolucao do proprio Mac, vale o que estiver nele
        };
        foreach (var v in new[] { 0, 100, 125, 150, 175, 200 }) escala.Items.Add(new Opcao<int>($"{v}%", v));
        RotularEscala();
        DpiChanged += (_, _) => RotularEscala();

        endereco.Escolheu += Carregar;
        endereco.Caixa.Leave += (_, _) => ConferirEndereco();
        endereco.Caixa.Enter += (_, _) => { if (IsHandleCreated) BeginInvoke(endereco.Caixa.SelectAll); }; // digitar troca tudo, endereco e nome
        apelido.Caixa.Leave += (_, _) => GuardarNome();
        FormClosing += (_, _) => GuardarNome();
        mostrar.Click += (_, _) => MostrarOpcoes(!aberto);
        esquecer.Click += (_, _) => Esquecer();
        conectar.Click += async (_, _) => await Conectar();
        Shown += async (_, _) =>
        {
            Focar();
            MostrarRecentes();
            _ = VerVersao();
            Arquivos.Limpar(); faxina.Tick += (_, _) => Arquivos.Limpar(); faxina.Start();
            if (direto != null && Achar(direto) != null && senha.Text != "") await Conectar();
        };
        Tema.Mudou += Pintar;

        PreencherLista();
        Carregar(direto ?? cfg.Maquinas.FirstOrDefault()?.Endereco ?? "");
        if (direto != null && endereco.Text == "") endereco.Text = direto; // ja nao esta guardado
        Pintar();
        MostrarOpcoes(false);
    }

    (AbaWin, Panel, CartaoWin[]) Aba(string nome, params CartaoWin[] cartoes)
    {
        var b = new AbaWin { Text = nome }; var p = new Panel();
        p.Controls.AddRange(cartoes);
        b.CheckedChanged += (_, _) => p.Visible = b.Checked;
        return (b, p, cartoes);
    }

    protected override void OnHandleCreated(EventArgs e) { base.OnHandleCreated(e); Tema.Janela(this, true); }
    protected override void OnLoad(EventArgs e) { base.OnLoad(e); RotularEscala(); Arrumar(); }
    protected override void OnDpiChanged(DpiChangedEventArgs e) { base.OnDpiChanged(e); Arrumar(); }
    protected override void WndProc(ref Message m)
    {
        base.WndProc(ref m);
        if (m.Msg == 0x1A && m.LParam != 0 && System.Runtime.InteropServices.Marshal.PtrToStringUni(m.LParam) == "ImmersiveColorSet") Tema.Reler(); // trocou o tema do Windows
    }
    protected override bool ProcessCmdKey(ref Message m, Keys k)
    {
        if (!aberto || k is not (Keys.Control | Keys.Tab) and not (Keys.Control | Keys.Shift | Keys.Tab)) return base.ProcessCmdKey(ref m, k);
        int i = Array.FindIndex(abas, a => a.Botao.Checked);
        var b = abas[(i + (k.HasFlag(Keys.Shift) ? abas.Length - 1 : 1)) % abas.Length].Botao; b.Checked = true; b.Focus();
        return true;
    }

    void Pintar()
    {
        BackColor = Tema.Fundo; ForeColor = Tema.Texto; rodape.BackColor = Tema.Rodape;
        foreach (var a in abas) { a.Pagina.BackColor = Tema.Fundo; foreach (var c in a.Cartoes) c.Pintar(); }
        foreach (var (c, n) in campos) { c.Pintar(); n.ForeColor = Tema.Texto; }
        apelido.Pintar(); paraTodos.ForeColor = Tema.Fraco;
        if (IsHandleCreated) Tema.Janela(this, true);
        Invalidate(true);
    }

    /// Poe tudo no lugar, no tamanho de letra do monitor. A janela tem sempre a mesma largura e so cresce para baixo.
    void Arrumar()
    {
        int E(float v) => Traco.E(this, v);
        SuspendLayout();
        if (fNormal.Unit != GraphicsUnit.Pixel || fNormal.Size != E(14))
        {
            var velhas = new[] { fNormal, fPequena, fTitulo, fForte };
            fNormal = new("Segoe UI", E(14), GraphicsUnit.Pixel); fPequena = new("Segoe UI", E(12), GraphicsUnit.Pixel);
            fTitulo = new("Segoe UI Semibold", E(20), GraphicsUnit.Pixel); fForte = new("Segoe UI Semibold", E(14), GraphicsUnit.Pixel);
            Font = fNormal;
            foreach (var a in abas) { a.Botao.Font = fNormal; a.Botao.Forte = fForte; foreach (var c in a.Cartoes) { c.Font = fNormal; c.Pequena = fPequena; if (c.Controle != null) c.Controle.Font = fNormal; if (c.Controle is CampoWin t) t.Caixa.Font = fNormal; } }
            foreach (var (c, n) in campos) { c.Font = c.Caixa.Font = n.Font = fNormal; }
            foreach (var c in new Control[] { lembrar, esquecer, mostrar, novidade, conectar, aviso }) c.Font = fNormal;
            paraTodos.Font = fPequena;
            foreach (var f in velhas) f.Dispose();
        }
        int largo = E(560), m = E(28), util = largo - 2 * m, x = E(16);
        foreach (var a in abas) { a.Botao.Visible = aberto; a.Botao.SetBounds(x, E(72), a.Botao.Ideal, E(38)); x = a.Botao.Right + E(4); }

        logon.Liso = !aberto; logon.Pintar();
        int d = aberto ? E(16) : 0, y = d;
        foreach (var (c, n) in campos)
        {
            n.SetBounds(d, y, util - 2 * d, E(22)); c.SetBounds(d, y + E(26), util - 2 * d, E(34)); c.PerformLayout(); y += E(72);
        }
        lembrar.SetBounds(d, y - E(2), lembrar.Ideal, E(28));
        esquecer.Visible = aberto; esquecer.SetBounds(util - d - esquecer.Ideal, y - E(3), esquecer.Ideal, E(30)); y += E(26) + d;
        logon.SetBounds(0, 0, util, y);

        int maior = 0, topo = aberto ? E(118) : E(72);
        foreach (var a in abas)
        {
            int cy = 0;
            foreach (var c in a.Cartoes)
            {
                if (c != logon)
                {
                    c.Visible = aberto;
                    if (!aberto) continue;
                    c.SetBounds(0, cy, util, E(70));
                    int l = c.Controle is ListaWin or CampoWin ? E(230) : c.Controle is BotaoWin b ? b.Ideal : E(150);
                    c.Controle!.SetBounds(util - E(16) - l, E(18), l, E(34)); c.Controle.PerformLayout();
                }
                cy = c.Bottom + E(8);
            }
            if (a.Pagina == paraTodos.Parent) paraTodos.SetBounds(0, cy, util, E(20));
            maior = Math.Max(maior, cy - E(8));
        }
        foreach (var a in abas) a.Pagina.SetBounds(m, topo, util, maior); // todas do tamanho da maior: a janela nao muda ao trocar de aba
        y = topo + maior + E(16);
        if (aviso.Text != "") { aviso.SetBounds(m, y, util, aviso.Altura(util)); y = aviso.Bottom + E(16); }
        aviso.Visible = aviso.Text != "";

        rodape.SetBounds(0, y, largo, E(67));
        int lc = Math.Max(E(130), conectar.Ideal);
        conectar.SetBounds(largo - m - lc, E(17), lc, E(34));
        mostrar.SetBounds(E(16), E(17), mostrar.Ideal, E(34));
        novidade.SetBounds(conectar.Left - E(8) - novidade.Ideal, E(17), novidade.Ideal, E(34));
        ClientSize = new Size(largo, rodape.Bottom);
        ResumeLayout(true);
        Invalidate(true);
    }

    protected override void OnPaint(PaintEventArgs e)
    {
        base.OnPaint(e);
        var g = e.Graphics; int l = this.E(40), x = this.E(82);
        g.InterpolationMode = System.Drawing.Drawing2D.InterpolationMode.HighQualityBicubic; g.PixelOffsetMode = System.Drawing.Drawing2D.PixelOffsetMode.HighQuality;
        g.DrawImage(icone, this.E(28), this.E(14), l, l);
        TextRenderer.DrawText(g, "Command Remote Desktop", fTitulo, new Rectangle(x, this.E(10), Width - x, this.E(28)), Tema.Texto, Traco.Linha1);
        TextRenderer.DrawText(g, T("Conecte ao seu Mac"), fNormal, new Rectangle(x, this.E(37), Width - x, this.E(20)), Tema.Fraco, Traco.Linha1);
    }
    protected override void Dispose(bool d)
    {
        if (d) { Tema.Mudou -= Pintar; faxina.Dispose(); icone.Dispose(); }
        base.Dispose(d);
    }

    string carregada = "";

    /// Pelo endereco ou, se nenhum bater, pelo nome.
    Maquina? Achar(string e)
    {
        e = e.Trim();
        Maquina? Por(Func<Maquina, string> o) => e == "" ? null : cfg.Maquinas.FirstOrDefault(m => o(m).Equals(e, StringComparison.OrdinalIgnoreCase));
        return Por(m => m.Endereco) ?? Por(m => m.NaLista()) ?? Por(m => m.Nome);
    }
    /// Deixa o campo como "endereco (nome)" e devolve so o endereco. Trocaram na mao? Se for um Mac guardado, traz os dados dele; se for novo, nao fica com o nome do outro.
    string ConferirEndereco()
    {
        var e = endereco.Text.Trim();
        int i = e.IndexOf(" (");
        var so = i > 0 ? e[..i].Trim() : e;
        if ((Achar(e) ?? Achar(so)) is { } m)
        {
            if (m.Endereco != carregada) Carregar(m.Endereco); else endereco.Text = m.NaLista();
            return m.Endereco;
        }
        endereco.Text = so;
        if (apelido.Text.Trim() == (Achar(carregada)?.Nome ?? "")) apelido.Text = "";
        return so;
    }
    /// O nome de um Mac ja guardado vale na hora, sem precisar conectar.
    void GuardarNome()
    {
        var alvo = ConferirEndereco();
        cfg = Config.Ler();
        var n = apelido.Text.Trim();
        if (Achar(alvo) is not { } m || m.Nome == n) return;
        m.Nome = n;
        cfg.Gravar();
        MostrarRecentes();
        PreencherLista();
        endereco.Text = m.NaLista();
    }
    void Focar()
    {
        abas[0].Botao.Checked = true;
        (endereco.Text == "" ? endereco.Caixa : usuario.Text == "" ? usuario.Caixa : senha.Text == "" ? senha.Caixa : (Control)conectar).Focus();
    }
    /// Num canto do rodape, sem interromper ninguem.
    async Task VerVersao()
    {
        var v = await Novidade.Procurar(Protocolo.Versao, DateTime.UtcNow, Novidade.PerguntarAoGitHub);
        if (IsDisposed) return;
        novidade.Text = v == null ? "" : T("Versão {0} disponível", v);
        novidade.Visible = v != null;
        Arrumar();
    }
    void Avisar(string t) { aviso.Text = t; Arrumar(); }
    void MostrarOpcoes(bool sim)
    {
        aberto = sim;
        abas[0].Botao.Checked = true;
        foreach (var a in abas) a.Pagina.Visible = a.Botao.Checked;
        mostrar.Seta = sim ? "\uE70E" : "\uE70D"; mostrar.Text = sim ? T("Ocultar opções") : T("Mostrar opções");
        Arrumar();
    }

    void PreencherLista()
    {
        endereco.Opcoes = [.. cfg.Maquinas.Select(m => m.NaLista())];
        endereco.Caixa.AutoCompleteCustomSource.Clear(); endereco.Caixa.AutoCompleteCustomSource.AddRange([.. cfg.Maquinas.SelectMany(m => new[] { m.NaLista(), m.Nome }).Where(t => t != "")]);
        endereco.PerformLayout(); endereco.Invalidate();
    }

    string monitor = "";
    void PreencherResolucoes()
    {
        var t = IsHandleCreated ? Screen.FromControl(this) : Screen.FromPoint(MousePosition);
        if (t.DeviceName == monitor) return;
        monitor = t.DeviceName;
        var antes = (janela.SelectedItem as Opcao<string>)?.Valor;
        janela.Items.Clear();
        janela.Items.Add(new Opcao<string>(T("Tela inteira ({0} × {1})", t.Bounds.Width, t.Bounds.Height), Maquina.ComoMinhaTela));
        foreach (var r in Monitor_.Resolucoes(t.DeviceName)) janela.Items.Add(new Opcao<string>($"{r.Width} × {r.Height}", $"{r.Width}x{r.Height}"));
        janela.Items.Add(new Opcao<string>(T("Manter a que o Mac já usa"), ""));
        if (antes != null) EscolherResolucao(antes);
    }
    int EscalaDoWindows => (int)Math.Round(DeviceDpi * 100 / 96.0);
    void RotularEscala()
    {
        bool era = Equals(escala.SelectedItem, escala.Items[0]);
        escala.Items[0] = new Opcao<int>(T("Igual ao Windows ({0}%)", EscalaDoWindows), 0);
        if (era) escala.SelectedItem = escala.Items[0];
    }
    void EscolherEscala(int v)
    {
        var o = escala.Items.Cast<Opcao<int>>().FirstOrDefault(o => o.Valor == v);
        escala.SelectedItem = o ?? escala.Items[0];
    }
    void EscolherResolucao(string v)
    {
        var o = janela.Items.Cast<Opcao<string>>().FirstOrDefault(o => o.Valor == v);
        if (o == null) janela.Items.Insert(1, o = new Opcao<string>(v.Replace("x", " × "), v)); // guardada em outro monitor
        janela.SelectedItem = o;
    }

    void Carregar(string e)
    {
        var m = Achar(e) ?? new Maquina();
        carregada = m.Endereco;
        endereco.Text = m.NaLista();
        apelido.Text = m.Nome;
        usuario.Text = m.Usuario;
        senha.Text = m.AbrirSenha();
        lembrar.Checked = m.Senha != "";
        cheia.Checked = m.TelaCheia;
        som.Checked = m.Som;
        copiar.Checked = m.Copiar;
        teclas.SelectedItem = teclas.Items.Cast<Opcao<Atalhos>>().FirstOrDefault(o => o.Valor == m.Teclas) ?? teclas.Items[0];
        bloquear.SelectedItem = bloquear.Items.Cast<Opcao<int>>().FirstOrDefault(o => o.Valor == (m.Bloquear ? m.Tolerancia : -1)) ?? bloquear.Items[1];
        apagar.Checked = m.ApagarMonitor;
        EscolherResolucao(m.Janela);
        EscolherEscala(m.Escala);
        qualidade.SelectedItem = qualidade.Items.Cast<Opcao<int>>().FirstOrDefault(o => o.Valor == m.MaxMbps) ?? qualidade.Items[0];
        esquecer.Enabled = m.Endereco != "";
        Avisar("");
    }

    void MostrarRecentes()
    {
        var tirados = Recentes.Atualizar(cfg.Maquinas);
        if (tirados.Count == 0) return;
        cfg = Config.Ler();
        foreach (var m in cfg.Maquinas.Where(m => tirados.Contains(m.Endereco, StringComparer.OrdinalIgnoreCase))) m.ForaDosRecentes = true;
        cfg.Gravar();
    }

    /// Rele antes de gravar: pode haver outra janela do app aberta, ligada a outro Mac.
    void Guardar(Maquina m)
    {
        cfg = Config.Ler();
        if (Achar(m.Endereco) is { } antiga) cfg.Maquinas.Remove(antiga);
        cfg.Maquinas.Insert(0, m);
        cfg.Gravar();
        MostrarRecentes();
    }

    void Esquecer()
    {
        cfg = Config.Ler();
        if (Achar(ConferirEndereco()) is not { } m) return;
        if (MessageBox.Show(this, T("Remover {0}? O endereço, a senha e as opções salvas serão apagados.", m.NaLista()), Program.Nome, MessageBoxButtons.YesNo, MessageBoxIcon.Warning, MessageBoxDefaultButton.Button2) != DialogResult.Yes) return;
        cfg = Config.Ler(); // outra janela pode ter mudado algo enquanto a pergunta estava aberta
        if (Achar(m.Endereco) is not { } agora) return;
        m = agora;
        cfg.Maquinas.Remove(m); conferidas.Remove(m.Endereco);
        cfg.Gravar();
        Config.EsquecerDanificado();
        MostrarRecentes();
        PreencherLista();
        Carregar(cfg.Maquinas.FirstOrDefault()?.Endereco ?? "");
        Focar();
    }

    readonly Dictionary<string, string> conferidas = new(StringComparer.OrdinalIgnoreCase); // confirmadas agora, mas ainda sem entrar

    /// Mac novo neste endereco: aceita se for um que ja se conhece por outro; senao, pergunta.
    bool Conferir(Maquina m, string identidade)
    {
        if (!cfg.Maquinas.Any(x => x.Identidade == identidade))
        {
            using var t = new TelaCodigo(identidade);
            if (t.ShowDialog(this) != DialogResult.OK) return false;
        }
        m.Identidade = conferidas[m.Endereco] = identidade;
        return true;
    }

    async Task Conectar()
    {
        Avisar("");
        var alvo = ConferirEndereco(); // com Enter, o campo nao chega a perder o foco
        if (alvo == "" || usuario.Text.Trim() == "" || senha.Text == "") { Avisar(T("Preencha computador, usuário e senha.")); Focar(); return; }
        int quando = ((Opcao<int>)bloquear.SelectedItem!).Valor;
        var m = new Maquina
        {
            Endereco = alvo, Identidade = Achar(alvo)?.Identidade is { Length: > 0 } i ? i : conferidas.GetValueOrDefault(alvo, ""), Nome = apelido.Text.Trim(), Usuario = usuario.Text.Trim(), TelaCheia = cheia.Checked, Som = som.Checked, Copiar = copiar.Checked, Teclas = ((Opcao<Atalhos>)teclas.SelectedItem!).Valor, Bloquear = quando >= 0, Tolerancia = quando >= 0 ? quando : 60, ApagarMonitor = apagar.Checked,
            Janela = ((Opcao<string>)janela.SelectedItem!).Valor, Escala = ((Opcao<int>)escala.SelectedItem!).Valor, MaxMbps = ((Opcao<int>)qualidade.SelectedItem!).Valor,
        };
        // Uma segunda conexao derrubaria a que ja esta aberta em outra janela.
        if (Recentes.TrazerParaFrente(m.Endereco) || m.Identidade != "" && Recentes.TrazerParaFrente(m.Identidade)) { Avisar(T("Este Mac já está aberto em outra janela.")); return; }
        m.GuardarSenha(lembrar.Checked ? senha.Text : "");
        conectar.Enabled = false; conectar.Text = T("Conectando...");
        var c = new Conexao();
        var chave = senha.Text;
        var b = Screen.FromControl(this).Bounds;
        var tela = m.Janela == Maquina.ComoMinhaTela ? $"{b.Width}x{b.Height}" : m.Janela;
        var pedida = Size.Empty; double vezes = 1;
        if (tela.Split('x') is [var pl, var pa] && int.TryParse(pl, out var largura) && int.TryParse(pa, out var altura))
        {
            (pedida, var retina, vezes) = Maquina.Medida(new Size(largura, altura), m.Escala > 0 ? m.Escala : EscalaDoWindows);
            tela = $"{pedida.Width}x{pedida.Height}" + (retina ? "@2" : "");
        }
        Task<string> Entrar(Conexao x) => x.Entrar(m.Identidade, m.Endereco, m.Usuario, chave, m.MaxMbps, m.Som, tela, m.Bloquear, m.ApagarMonitor, m.Copiar, m.Tolerancia);
        async Task<Conexao> Religar()
        {
            var n = new Conexao();
            try { await Entrar(n); return n; } catch { n.Dispose(); throw; }
        }
        try
        {
            string recado;
            try { recado = await Entrar(c); }
            catch (MacNovo n)
            {
                c.Dispose();
                if (Recentes.TrazerParaFrente(n.Identidade)) { Avisar(T("Este Mac já está aberto em outra janela.")); return; } // endereco novo de um Mac ja aberto
                if (!Conferir(m, n.Identidade)) return;
                c = new Conexao();
                recado = await Entrar(c);
            }
            Guardar(m);
            PreencherLista();
            Carregar(m.Endereco);
            var s = new TelaSessao(c, m.Titulo(), null, m, Religar, () => { m.Nome = Config.Ler().Maquinas.FirstOrDefault(x => x.Endereco.Equals(m.Endereco, StringComparison.OrdinalIgnoreCase))?.Nome ?? m.Nome; Guardar(m); }, pedida, vezes); // o nome pode ter mudado em outra janela
            s.FormClosed += (_, _) => { Carregar(m.Endereco); Show(); Activate(); Avisar(s.Motivo); };
            Hide();
            s.Show();
            if (recado != "") MessageBox.Show(s, recado, Program.Nome, MessageBoxButtons.OK, MessageBoxIcon.Information);
        }
        catch (Exception e) { c.Dispose(); Avisar(e.Message); }
        finally { conectar.Enabled = true; conectar.Text = T("Conectar"); }
    }
}
