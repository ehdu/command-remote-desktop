using System.Buffers.Binary;
using System.Text;
using System.Text.Json;

namespace CommandRemoteDesktop;

sealed record ItemArq(string nome, long tam, bool pasta);
/// imagem: um PNG que foi copiado como imagem, e nao como arquivo. Uma versao antiga ignora a marca e recebe o arquivo.
/// segue: este Mac termina de mandar uma copia mesmo que outra coisa seja copiada no meio.
sealed record ListaArq(uint id, List<ItemArq> itens, bool imagem = false, bool segue = false)
{
    public long Total => itens.Aggregate(0L, (s, i) => i.tam > long.MaxValue - s ? long.MaxValue : s + i.tam); // Sum daria erro com um tamanho absurdo
}

/// Copia de arquivos nos dois sentidos. Os eventos podem vir de qualquer thread.
sealed class Arquivos : IDisposable
{
    public static readonly string Raiz = Path.Combine(Path.GetTempPath(), "CommandRemoteDesktop");
    readonly Conexao con;
    readonly SemaphoreSlim janela = new(Pedacos.Janela);
    volatile Pedacos? pedacos; // da copia que esta indo
    CancellationTokenSource? enviando;
    uint proximo = 1;

    ListaArq? oferta;
    string pasta = "";
    string[] nomes = []; // onde cada item da oferta fica dentro da pasta
    int indice;
    long falta, recebidos;
    FileStream? aberto;
    bool baixando;
    readonly Lock trava = new();

    public event Action<ListaArq>? AoOferecer;
    public event Action<string, long, long>? AoAndar;   // texto, feito, total
    public event Action? AoChegarNoMac;
    public event Action<List<string>, bool>? AoChegarNoWindows;
    public event Action<string>? AoFalhar;

    public Arquivos(Conexao con)
    {
        this.con = con;
        con.AoReceberArquivo += Tratar;
    }

    /// Apaga as copias que ja foram coladas. A que ainda esta na area de transferencia fica ate um dia. Chamar na linha da janela.
    public static void Limpar()
    {
        try
        {
            if (!Directory.Exists(Raiz) || !Directory.GetDirectories(Raiz).Any(d => Directory.GetCreationTime(d) < DateTime.Now.AddHours(-1))) return;
            Limpar(Raiz, Clipboard.ContainsFileDropList() ? [.. Clipboard.GetFileDropList().Cast<string>()] : [], DateTime.Now);
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException or System.Runtime.InteropServices.ExternalException) { } // copia ocupada por outro programa: fica para a proxima
    }
    public static void Limpar(string raiz, string[] copiados, DateTime agora)
    {
        foreach (var d in Directory.GetDirectories(raiz))
        {
            bool emUso = copiados.Any(c => c.StartsWith(d + Path.DirectorySeparatorChar, StringComparison.OrdinalIgnoreCase));
            if (agora - Directory.GetCreationTime(d) <= (emUso ? TimeSpan.FromDays(1) : TimeSpan.FromHours(1))) continue;
            try { Directory.Delete(d, true); } catch (Exception e) when (e is IOException or UnauthorizedAccessException) { }
        }
    }

    static double Agora => System.Diagnostics.Stopwatch.GetTimestamp() * 1000.0 / System.Diagnostics.Stopwatch.Frequency;
    static byte[] Id(uint v) { var d = new byte[4]; BinaryPrimitives.WriteUInt32BigEndian(d, v); return d; }

    void Tratar(byte tipo, byte[] d)
    {
        uint id = d.Length >= 4 ? BinaryPrimitives.ReadUInt32BigEndian(d) : 0;
        lock (trava)
        {
            try
            {
                switch (tipo)
                {
                    case Msg.ArqOferta:
                        FecharDownload();
                        var antes = fluxo;
                        oferta = JsonSerializer.Deserialize<ListaArq>(d);
                        if (oferta is { segue: false } && antes is { Andando: true }) antes.Quebrar(); // misturaria os arquivos das duas
                        if (oferta != null) AoOferecer?.Invoke(oferta);
                        break;
                    case Msg.ArqDadosMac when id == fluxo?.Lista.id && fluxo.Chegou(d): AoAndar?.Invoke("", 0, 0); break;
                    case Msg.ArqDadosMac when baixando && id == oferta?.id: Gravar(d.AsSpan(4)); con.Enviar(Msg.ArqAck, Id(id)); break;
                    case Msg.ArqFimMac when baixando && id == oferta?.id:
                        if (indice < oferta.itens.Count) throw new IOException(T("a cópia chegou incompleta"));
                        baixando = false;
                        AoChegarNoWindows?.Invoke(oferta.itens.Zip(nomes).Where(p => !p.First.nome.Contains('/')).Select(p => Destino(p.Second)).ToList(), oferta.imagem);
                        break;
                    case Msg.ArqAckMac: if (id == ultimoId) pedacos?.Chegou(Agora); try { janela.Release(); } catch (SemaphoreFullException) { } break;
                    case Msg.ArqPronto when id == ultimoId: ultimoId = 0; Interlocked.Exchange(ref esperaAte, 0); AoChegarNoMac?.Invoke(); break;
                    case Msg.ArqErro when fluxo?.Limpou() == true: break;
                    case Msg.ArqErro: fluxo?.Quebrar(); Interlocked.Exchange(ref esperaAte, 0); enviando?.Cancel(); FecharDownload(); AoFalhar?.Invoke(Encoding.UTF8.GetString(d)); break;
                }
            }
            catch (Exception e) when (e is IOException or UnauthorizedAccessException or JsonException or ArgumentException or NotSupportedException)
            {
                FecharDownload();
                con.Enviar(Msg.ArqCancelar, default);
                AoFalhar?.Invoke(T("Falha ao copiar:") + " " + e.Message);
            }
        }
    }

    // ---- Mac -> Windows

    FluxoMac? fluxo; // a copia que esta sendo colada, ou a ultima que foi
    public bool Colando => fluxo is { Andando: true };

    /// Poe na area de transferencia do Windows os arquivos oferecidos; so vem quando alguem colar. Devolve o numero da copia, ou 0.
    public uint Prometer()
    {
        ListaArq l; lock (trava) { if (oferta == null) return 0; l = oferta; }
        var f = new FluxoMac(l, id => con.Enviar(Msg.ArqPedir, Id(id)), id => con.Enviar(Msg.ArqAck, Id(id)), () => con.Enviar(Msg.ArqCancelar, default));
        return CopiaDoMac.Colocar(new CopiaDoMac(f, Comecar));
    }
    /// O Mac manda uma copia por vez.
    bool Comecar(FluxoMac f)
    {
        lock (trava)
        {
            if (acabou) return false;
            if (f == fluxo) return true;
            if (baixando || Colando) { AoFalhar?.Invoke(T("Espere a cópia em andamento terminar e cole de novo.")); return false; }
            fluxo?.Quebrar(); fluxo = f;
            return true;
        }
    }
    bool acabou;

    /// Traz para uma pasta temporaria os arquivos que o Mac ofereceu.
    public void Baixar()
    {
        lock (trava)
        {
            if (oferta == null || baixando) return;
            try
            {
                nomes = Nomes(oferta.itens);
                pasta = Path.Combine(Raiz, Guid.NewGuid().ToString("N"));
                Directory.CreateDirectory(pasta);
                indice = -1; falta = 0; recebidos = 0; baixando = true;
                Avancar();
                con.Enviar(Msg.ArqPedir, Id(oferta.id));
            }
            catch (Exception e) when (e is IOException or UnauthorizedAccessException or ArgumentException) { FecharDownload(); AoFalhar?.Invoke(T("Falha ao copiar:") + " " + e.Message); }
        }
    }

    static readonly char[] ruins = Path.GetInvalidFileNameChars();
    static readonly HashSet<string> reservados = new(StringComparer.OrdinalIgnoreCase) { "CON", "PRN", "AUX", "NUL", "COM1", "COM2", "COM3", "COM4", "COM5", "COM6", "COM7", "COM8", "COM9", "LPT1", "LPT2", "LPT3", "LPT4", "LPT5", "LPT6", "LPT7", "LPT8", "LPT9" };

    /// Nome ja limpo -> caminho completo, sempre dentro da pasta temporaria.
    string Destino(string nome)
    {
        var c = Path.GetFullPath(Path.Combine(pasta, nome));
        if (!c.StartsWith(pasta + Path.DirectorySeparatorChar)) throw new IOException(T("nome de arquivo inválido"));
        return c;
    }
    public static string[] Limpo(string nome) => nome.Split('/').Select(p =>
        {
            var s = string.Concat(p.Select(c => ruins.Contains(c) ? '_' : c)).TrimEnd('.', ' ');
            if (s == "") s = "_";
            return reservados.Contains(s.Split('.')[0]) ? "_" + s : s;
        }).ToArray();

    /// Nomes diferentes no Mac podem virar o mesmo aqui ("a:1" e "a?1", "Foto" e "foto"): o segundo ganha " (2)", em vez de apagar o primeiro.
    /// Um caminho por item, na mesma ordem. O que esta dentro de uma pasta que mudou de nome vai junto com ela.
    public static string[] Nomes(IReadOnlyList<ItemArq> itens)
    {
        var usados = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        var vezes = new Dictionary<string, int>(StringComparer.OrdinalIgnoreCase);
        var pastas = new Dictionary<string, string>(); // pasta no Mac -> pasta aqui
        var deduzidas = new HashSet<string>();         // pastas que ainda nao vieram na lista, so um item de dentro delas
        string Livre(string dentro, string nome, bool pasta)
        {
            var c = Path.Combine(dentro, nome);
            if (usados.Add(c)) return c;
            var fim = pasta ? "" : Path.GetExtension(nome);
            if (fim.Length == nome.Length) fim = ""; // ".gitignore" nao e so extensao
            int n = vezes.GetValueOrDefault(c, 1);
            string novo;
            do novo = Path.Combine(dentro, $"{nome[..^fim.Length]} ({++n}){fim}"); while (!usados.Add(novo));
            vezes[c] = n;
            return novo;
        }
        var saida = new string[itens.Count];
        for (int i = 0; i < saida.Length; i++)
        {
            var partes = itens[i].nome.Split('/'); var limpas = Limpo(itens[i].nome);
            string mac = "", aqui = "";
            for (int p = 0; p < partes.Length - 1; p++)
            {
                mac += partes[p] + "/";
                if (!pastas.TryGetValue(mac, out var ja)) { pastas[mac] = ja = Livre(aqui, limpas[p], true); deduzidas.Add(mac); }
                aqui = ja;
            }
            mac += partes[^1] + "/";
            saida[i] = itens[i].pasta && deduzidas.Remove(mac) ? pastas[mac] : Livre(aqui, limpas[^1], itens[i].pasta);
            if (itens[i].pasta) pastas[mac] = saida[i];
        }
        return saida;
    }

    void Avancar()
    {
        while (falta == 0)
        {
            aberto?.Dispose(); aberto = null;
            if (++indice >= oferta!.itens.Count) return;
            var i = oferta.itens[indice];
            var c = Destino(nomes[indice]);
            if (i.pasta) { Directory.CreateDirectory(c); continue; }
            Directory.CreateDirectory(Path.GetDirectoryName(c)!);
            aberto = File.Create(c);
            falta = i.tam;
        }
    }

    void Gravar(ReadOnlySpan<byte> d)
    {
        while (d.Length > 0)
        {
            if (aberto == null || falta <= 0) throw new IOException(T("dados a mais"));
            int n = (int)Math.Min(d.Length, falta);
            aberto.Write(d[..n]);
            d = d[n..]; falta -= n; recebidos += n;
            if (falta == 0) Avancar();
        }
        AoAndar?.Invoke(T("Trazendo do Mac"), recebidos, oferta!.Total);
    }

    void FecharDownload() { baixando = false; aberto?.Dispose(); aberto = null; }

    // ---- Windows -> Mac

    /// Vale ate o Mac confirmar que gravou tudo (ou desistirmos de esperar).
    public bool Enviando => enviando != null || Environment.TickCount64 < Interlocked.Read(ref esperaAte);
    long esperaAte;
    uint ultimoId; // so a confirmacao da copia mais recente vale

    /// Soma os tamanhos, pastas inclusive, e para assim que passar do limite.
    public static long Tamanho(IEnumerable<string> caminhos, long limite)
    {
        long total = 0; int n = 0;
        void Somar(string c)
        {
            if (total > limite) return;
            if (++n > 2000) { total = limite + 1; return; }
            var at = File.GetAttributes(c);
            if (!at.HasFlag(FileAttributes.Directory)) { total += new FileInfo(c).Length; return; }
            if (at.HasFlag(FileAttributes.ReparsePoint)) return;
            foreach (var f in Directory.EnumerateFileSystemEntries(c)) Somar(f);
        }
        foreach (var c in caminhos) Somar(c);
        return total;
    }

    public async void Enviar(IReadOnlyList<string> caminhos, bool imagem = false)
    {
        if (enviando != null) return;
        var cts = enviando = new CancellationTokenSource();
        try
        {
            await Task.Run(async () =>
            {
                var itens = new List<ItemArq>(); var fontes = new List<string>();
                void Somar(string c, string nome)
                {
                    cts.Token.ThrowIfCancellationRequested();
                    if (itens.Count > 20000) throw new IOException(T("arquivos demais para copiar de uma vez"));
                    var at = File.GetAttributes(c);
                    if (at.HasFlag(FileAttributes.ReparsePoint) && at.HasFlag(FileAttributes.Directory)) return; // juncao: evita copiar em circulo
                    if (at.HasFlag(FileAttributes.Directory))
                    {
                        itens.Add(new(nome, 0, true)); fontes.Add(c);
                        foreach (var f in Directory.EnumerateFileSystemEntries(c)) Somar(f, nome + "/" + Path.GetFileName(f));
                    }
                    else { itens.Add(new(nome, new FileInfo(c).Length, false)); fontes.Add(c); }
                }
                foreach (var c in caminhos) Somar(c, Path.GetFileName(c.TrimEnd('\\')) is { Length: > 0 } n ? n : T("Disco") + " " + c[0]);
                var lista = new ListaArq(proximo++, itens, imagem);
                var id = Id(lista.id);
                while (janela.CurrentCount < Pedacos.Janela) janela.Release();
                var ritmo = new Pedacos();
                var inicio = JsonSerializer.SerializeToUtf8Bytes(lista);
                // Junto com a conferencia: um cancelamento sai sempre depois do inicio, ou entao o inicio nao sai.
                lock (trava) { cts.Token.ThrowIfCancellationRequested(); ultimoId = lista.id; pedacos = ritmo; con.Enviar(Msg.ArqInicio, inicio); }
                long feito = 0, total = lista.Total;
                var buf = new byte[4 + Pedacos.Maior];
                id.CopyTo(buf, 0);
                for (int i = 0; i < itens.Count; i++)
                {
                    if (itens[i].pasta || itens[i].tam == 0) continue;
                    using var f = new FileStream(fontes[i], FileMode.Open, FileAccess.Read, FileShare.ReadWrite);
                    for (long resta = itens[i].tam; resta > 0;)
                    {
                        await janela.WaitAsync(cts.Token);
                        int n = await f.ReadAsync(buf.AsMemory(4, (int)Math.Min(resta, ritmo.Tamanho)), cts.Token);
                        if (n == 0) throw new IOException(T("o arquivo mudou durante a cópia"));
                        ritmo.Saiu(Agora);
                        con.Enviar(Msg.ArqDados, buf.AsSpan(0, 4 + n));
                        resta -= n; feito += n;
                        AoAndar?.Invoke(T("Enviando para o Mac"), feito, total);
                    }
                }
                Interlocked.Exchange(ref esperaAte, Environment.TickCount64 + 15000);
                con.Enviar(Msg.ArqFim, id);
            }, cts.Token);
        }
        catch (OperationCanceledException) { }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException) { con.Enviar(Msg.ArqCancelar, default); AoFalhar?.Invoke(T("Falha ao copiar:") + " " + e.Message); }
        finally { enviando = null; }
    }

    public void Cancelar()
    {
        enviando?.Cancel();
        Interlocked.Exchange(ref esperaAte, 0);
        lock (trava) { ultimoId = 0; FecharDownload(); }
        con.Enviar(Msg.ArqCancelar, default);
    }

    public void Dispose() { enviando?.Cancel(); lock (trava) { acabou = true; FecharDownload(); fluxo?.Quebrar(); } CopiaDoMac.Tirar(); }
}

/// Cartao de aviso sobre a tela do Mac, no estilo do Windows 11. Nao rouba o foco.
/// Com titulo, fica no centro (conexao perdida); sem titulo, no canto (copia de arquivos).
sealed class PainelArquivos : Form
{
    readonly Botao acao = new(), fechar = new() { Text = T("Fechar") };
    readonly System.Windows.Forms.Timer some = new(), giro = new() { Interval = 16 };
    string titulo = "", texto = "";
    int parte = -1, passo;
    bool esperando;
    float escala = 1;
    Rectangle rTitulo, rTexto, rLinha;
    Font fTitulo = new("Segoe UI", 1), fTexto = new("Segoe UI", 1);
    Action? aoClicar;

    public PainelArquivos()
    {
        FormBorderStyle = FormBorderStyle.None; ShowInTaskbar = false; StartPosition = FormStartPosition.Manual;
        AutoScaleMode = AutoScaleMode.None; DoubleBuffered = true;
        Controls.Add(acao); Controls.Add(fechar);
        acao.Click += (_, _) => aoClicar?.Invoke();
        fechar.Click += (_, _) => { aoRecusar?.Invoke(); Hide(); };
        some.Tick += (_, _) => { some.Stop(); Hide(); };
        giro.Tick += (_, _) => { passo++; Invalidate(Rectangle.Inflate(rLinha, 2, 2)); };
    }

    Action? aoRecusar;

    /// Com titulo, fica no centro; sem, no canto. `recusar` = texto do segundo botao, que so fecha e chama `aoRecusar`.
    public void Mostrar(Form dono, string t, string? botao, Action? clique, int porMil = -1, int segundos = 0, string? titulo = null, bool espera = true, string? recusar = null, Action? aoRecusar = null)
    {
        some.Stop(); Vestir();
        espera &= titulo != null && porMil < 0; esperando = espera; this.aoRecusar = aoRecusar;
        fechar.Text = recusar ?? T("Fechar");
        texto = t; this.titulo = titulo ?? ""; parte = porMil; aoClicar = clique;
        acao.Text = botao ?? ""; acao.Exibir(botao != null);
        acao.Principal = !espera && porMil < 0;
        fechar.Exibir(recusar != null || titulo == null && porMil < 0); // so esconde o aviso
        Arrumar(dono.DeviceDpi / 96f);
        Location = titulo != null
            ? new Point(dono.Left + (dono.Width - Width) / 2, dono.Top + (dono.Height - Height) / 2)
            : new Point(dono.Bounds.Right - Width - (int)(24 * escala), dono.Bounds.Bottom - Height - (int)(24 * escala));
        giro.Enabled = espera;
        if (!Visible && dono.Visible) Show(dono);
        Invalidate();
        if (segundos > 0) { some.Interval = segundos * 1000; some.Start(); }
    }

    int E(float v) => (int)Math.Round(v * escala);

    /// Tudo em uma coluna, com a mesma margem dos quatro lados; botoes embaixo, a direita.
    void Arrumar(float nova)
    {
        if (nova != escala || fTitulo.Unit != GraphicsUnit.Pixel)
        {
            escala = nova;
            fTitulo.Dispose(); fTexto.Dispose();
            fTitulo = new Font("Segoe UI Semibold", 18 * escala, GraphicsUnit.Pixel);
            fTexto = new Font("Segoe UI", 14 * escala, GraphicsUnit.Pixel);
            acao.Font = fechar.Font = fTexto;
        }
        int m = E(24), l = E(360), util = l - 2 * m, y = m;
        rTitulo = Rectangle.Empty;
        if (titulo != "") { rTitulo = new(m, y, util, TextRenderer.MeasureText(titulo, fTitulo, new Size(util, 0), formato).Height); y = rTitulo.Bottom + E(6); }
        rTexto = new(m, y, util, TextRenderer.MeasureText(texto, fTexto, new Size(util, 0), formato).Height); y = rTexto.Bottom;
        rLinha = Rectangle.Empty;
        if (parte >= 0 || esperando) { rLinha = new(m, y + E(16), util, Math.Max(2, E(4))); y = rLinha.Bottom; }
        int x = l - m;
        if (acao.Visivel || fechar.Visivel)
        {
            y += E(20);
            foreach (var b in new[] { fechar, acao })
            {
                if (!b.Visivel) continue;
                int lb = Math.Max(E(96), TextRenderer.MeasureText(b.Text, fTexto).Width + E(24));
                b.Bounds = new(x - lb, y, lb, E(32)); b.Raio = E(4);
                x -= lb + E(8);
            }
            y += E(32);
        }
        ClientSize = new Size(l, y + m);
    }

    const TextFormatFlags formato = TextFormatFlags.WordBreak | TextFormatFlags.NoPadding | TextFormatFlags.NoPrefix | TextFormatFlags.EndEllipsis;

    protected override void OnPaint(PaintEventArgs e)
    {
        var g = e.Graphics;
        g.SmoothingMode = System.Drawing.Drawing2D.SmoothingMode.AntiAlias;
        if (titulo != "") TextRenderer.DrawText(g, titulo, fTitulo, rTitulo, Tema.Texto, formato);
        TextRenderer.DrawText(g, texto, fTexto, rTexto, titulo != "" ? Tema.Fraco : Tema.Texto, formato);
        if (rLinha.IsEmpty) return;
        Barrinha(g, Tema.Trilho, rLinha);
        if (parte >= 0) { int c = (int)(rLinha.Width * (long)Math.Clamp(parte, 0, 1000) / 1000); if (c >= rLinha.Height) Barrinha(g, Tema.Destaque, new(rLinha.X, rLinha.Y, c, rLinha.Height)); return; }
        // Vai e volta enquanto espera, sem prometer quanto falta.
        int w = rLinha.Width / 3; double f = (1 - Math.Cos(passo * 0.035)) / 2;
        Barrinha(g, Tema.Destaque, new(rLinha.X + (int)((rLinha.Width - w) * f), rLinha.Y, w, rLinha.Height));
    }

    static void Barrinha(Graphics g, Color c, Rectangle r) { using var b = new SolidBrush(c); using var p = Traco.Redondo(r, r.Height / 2f); g.FillPath(b, p); }

    sealed class Botao : Button
    {
        public bool Principal, Visivel = true; public int Raio = 4;
        bool sobre, apertado;
        public Botao() { SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer, true); SetStyle(ControlStyles.Selectable, false); TabStop = false; }
        // Visible devolve false enquanto o cartao esta escondido; Visivel guarda o que foi pedido.
        public void Exibir(bool sim) { Visivel = sim; Visible = sim; }
        protected override void OnMouseEnter(EventArgs e) { sobre = true; Invalidate(); base.OnMouseEnter(e); }
        protected override void OnMouseLeave(EventArgs e) { sobre = apertado = false; Invalidate(); base.OnMouseLeave(e); }
        protected override void OnMouseDown(MouseEventArgs e) { apertado = true; Invalidate(); base.OnMouseDown(e); }
        protected override void OnMouseUp(MouseEventArgs e) { apertado = false; Invalidate(); base.OnMouseUp(e); }
        protected override void OnPaint(PaintEventArgs e)
        {
            var g = e.Graphics; g.Clear(Tema.Mensagem);
            var c = Principal ? (apertado ? Tema.DestaqueAperta : sobre ? Tema.DestaqueSobre : Tema.Destaque) : (apertado ? Tema.BotaoAperta : sobre ? Tema.BotaoSobre : Tema.Botao);
            Traco.Caixa(g, new RectangleF(0, 0, Width, Height), Raio, c, Principal ? null : Tema.BotaoBorda);
            TextRenderer.DrawText(g, Text, Font, ClientRectangle, Principal ? Tema.NoDestaque : Tema.Texto, Traco.Meio);
        }
    }

    protected override void OnHandleCreated(EventArgs e) { base.OnHandleCreated(e); Vestir(); }
    /// Cores do tema, cantos redondos e contorno do Windows 11.
    void Vestir()
    {
        BackColor = Tema.Mensagem;
        if (!IsHandleCreated) return;
        int redondo = 2, escuro = Tema.Escuro ? 1 : 0, cor = ColorTranslator.ToWin32(Tema.MensagemBorda);
        DwmSetWindowAttribute(Handle, 33, ref redondo, 4); DwmSetWindowAttribute(Handle, 20, ref escuro, 4); DwmSetWindowAttribute(Handle, 34, ref cor, 4);
    }
    protected override void OnDpiChanged(DpiChangedEventArgs e) => e.Cancel = true; // o tamanho segue a janela do Mac, em Mostrar
    protected override void OnVisibleChanged(EventArgs e) { base.OnVisibleChanged(e); if (!Visible) giro.Stop(); }
    protected override void Dispose(bool d) { if (d) { some.Dispose(); giro.Dispose(); fTitulo.Dispose(); fTexto.Dispose(); } base.Dispose(d); }

    public static string Tamanho(long b) => b >= 1L << 30 ? $"{b / (double)(1L << 30):0.0}\u00A0GB" : b >= 1 << 20 ? $"{b / (double)(1 << 20):0.0}\u00A0MB" : $"{Math.Max(1, b / 1024)}\u00A0KB";
    protected override bool ShowWithoutActivation => true;
    protected override CreateParams CreateParams { get { var c = base.CreateParams; c.ExStyle |= 0x08000000; c.ClassStyle |= 0x00020000; return c; } }
    [System.Runtime.InteropServices.DllImport("dwmapi.dll")] static extern int DwmSetWindowAttribute(IntPtr h, int a, ref int v, int t);
}
