using System.Buffers.Binary;
using System.Net;
using System.Net.Security;
using System.Net.Sockets;
using System.Security.Authentication;
using System.Security.Cryptography;
using System.Security.Cryptography.X509Certificates;
using System.Text;
using System.Text.Json;
using CommandRemoteDesktop;

/// Um Mac de mentira, nesta maquina, para conferir a promessa principal: a senha so vai para o Mac conhecido.
[Collection("pasta")]
public sealed class ConexaoTestes : IDisposable
{
    const string Senha = "segredo-que-nao-pode-vazar";
    readonly string antes = Registro.Pasta, pasta = Path.Combine(Path.GetTempPath(), "crd-teste-" + Guid.NewGuid().ToString("N"));
    readonly TcpListener porta = new(IPAddress.Loopback, 0);
    readonly X509Certificate2 certificado;
    string Identidade => Convert.ToHexString(SHA256.HashData(certificado.RawData));

    public ConexaoTestes()
    {
        Registro.Pasta = Path.Combine(pasta, "app");
        using var k = ECDsa.Create(ECCurve.NamedCurves.nistP256);
        using var c = new CertificateRequest("CN=Mac de mentira", k, HashAlgorithmName.SHA256).CreateSelfSigned(DateTimeOffset.Now.AddDays(-1), DateTimeOffset.Now.AddDays(1));
        certificado = X509CertificateLoader.LoadPkcs12(c.Export(X509ContentType.Pfx), null);
        porta.Start();
    }
    public void Dispose() { porta.Stop(); certificado.Dispose(); Registro.Pasta = antes; if (Directory.Exists(pasta)) Directory.Delete(pasta, true); }

    Conexao Nova() => new() { NaPorta = ((IPEndPoint)porta.LocalEndpoint).Port };
    static Task<string> Entrar(Conexao c, string identidade) => c.Entrar(identidade, "127.0.0.1", "eu", Senha, 25, false);

    /// Tudo o que chegou ja decifrado, ate o outro lado fechar.
    async Task<byte[]> Ouvir()
    {
        using var t = await porta.AcceptTcpClientAsync(); using var s = new SslStream(t.GetStream());
        var m = new MemoryStream();
        try { await s.AuthenticateAsServerAsync(certificado); await s.CopyToAsync(m); }
        catch (Exception e) when (e is IOException or AuthenticationException) { }
        return m.ToArray();
    }
    static async Task<(byte Tipo, byte[] D)> Ler(Stream s)
    {
        var cab = new byte[5]; await s.ReadExactlyAsync(cab);
        var d = new byte[BinaryPrimitives.ReadInt32BigEndian(cab.AsSpan(1))]; await s.ReadExactlyAsync(d);
        return (cab[0], d);
    }
    static async Task Mandar(Stream s, byte tipo, byte[] d)
    {
        var p = new byte[5 + d.Length]; p[0] = tipo; BinaryPrimitives.WriteInt32BigEndian(p.AsSpan(1), d.Length); d.CopyTo(p, 5);
        await s.WriteAsync(p);
    }

    [Fact]
    public async Task OutroMacNoMesmoEnderecoNaoRecebeNada()
    {
        var ouviu = Ouvir();
        using (var c = Nova()) await Assert.ThrowsAsync<Recusado>(() => Entrar(c, new string('A', 64)));
        Assert.Empty(await ouviu.WaitAsync(TimeSpan.FromSeconds(10)));
    }

    [Fact]
    public async Task PrimeiraVezMostraOCodigoSemMandarNada()
    {
        var ouviu = Ouvir();
        using (var c = Nova()) Assert.Equal(Identidade, (await Assert.ThrowsAsync<MacNovo>(() => Entrar(c, ""))).Identidade);
        Assert.Empty(await ouviu.WaitAsync(TimeSpan.FromSeconds(10)));
    }

    [Fact]
    public async Task QuemNaoCifraNaoRecebeASenha()
    {
        var ouviu = Task.Run(async () =>
        {
            using var t = await porta.AcceptTcpClientAsync(); var s = t.GetStream(); var m = new MemoryStream(); var b = new byte[4096];
            m.Write(b, 0, await s.ReadAsync(b));
            await s.WriteAsync("nao falo TLS\r\n"u8.ToArray());
            try { await s.CopyToAsync(m); } catch (IOException) { }
            return m.ToArray();
        });
        using (var c = Nova()) await Assert.ThrowsAnyAsync<Exception>(() => Entrar(c, Identidade));
        Assert.DoesNotContain(Senha, Encoding.Latin1.GetString(await ouviu.WaitAsync(TimeSpan.FromSeconds(10))));
    }

    /// O contrario dos outros: sem este, eles passariam mesmo que a senha nunca fosse para ninguem. E o arquivo chega inteiro, seja qual for o tamanho dos pedacos.
    [Fact]
    public async Task OMacConhecidoRecebeASenhaEOArquivoInteiro()
    {
        var mac = Task.Run(async () =>
        {
            using var t = await porta.AcceptTcpClientAsync(); using var s = new SslStream(t.GetStream());
            await s.AuthenticateAsServerAsync(certificado);
            var (tipo, d) = await Ler(s); Assert.Equal(Msg.Entrar, tipo);
            var senha = JsonSerializer.Deserialize<Dictionary<string, string>>(d)!["senha"];
            await Mandar(s, Msg.Resposta, [1]);
            var m = new MemoryStream(); var tamanhos = new HashSet<int>();
            while (true)
            {
                (tipo, d) = await Ler(s);
                if (tipo == Msg.ArqDados) { m.Write(d, 4, d.Length - 4); tamanhos.Add(d.Length - 4); await Mandar(s, Msg.ArqAckMac, d[..4]); }
                if (tipo == Msg.ArqFim) { await Mandar(s, Msg.ArqPronto, d); return (senha, m.ToArray(), tamanhos.Max()); }
            }
        });
        var dados = RandomNumberGenerator.GetBytes(5_000_003);
        Directory.CreateDirectory(pasta); var arq = Path.Combine(pasta, "a.bin"); File.WriteAllBytes(arq, dados);
        using var c = Nova();
        Assert.Equal("", await Entrar(c, Identidade));
        using var a = new Arquivos(c); var chegou = new TaskCompletionSource(); a.AoChegarNoMac += chegou.SetResult;
        c.Iniciar(); a.Enviar([arq]);
        var (veio, bytes, maior) = await mac.WaitAsync(TimeSpan.FromSeconds(30));
        await chegou.Task.WaitAsync(TimeSpan.FromSeconds(10));
        Assert.Equal(Senha, veio); Assert.Equal(dados, bytes); Assert.InRange(maior, 16 * 1024 + 1, Pedacos.Maior);
    }

    /// Quatro arquivos no Mac tem de ser quatro aqui, cada um com o seu conteudo.
    [Fact]
    public async Task NomesParecidosChegamTodos()
    {
        string[] nomes = ["nota:1.txt", "nota?1.txt", "Foto.png", "foto.png"];
        var mac = Task.Run(async () =>
        {
            using var t = await porta.AcceptTcpClientAsync(); using var s = new SslStream(t.GetStream());
            await s.AuthenticateAsServerAsync(certificado);
            await Ler(s); await Mandar(s, Msg.Resposta, [1]);
            await Mandar(s, Msg.ArqOferta, JsonSerializer.SerializeToUtf8Bytes(new ListaArq(7, [.. nomes.Select(n => new ItemArq(n, 1, false))])));
            while ((await Ler(s)).Tipo != Msg.ArqPedir) { }
            await Mandar(s, Msg.ArqDadosMac, [0, 0, 0, 7, .. "1234"u8]);
            await Mandar(s, Msg.ArqFimMac, [0, 0, 0, 7]);
            try { while (true) await Ler(s); } catch (IOException) { }
        });
        var chegou = new TaskCompletionSource<List<string>>(TaskCreationOptions.RunContinuationsAsynchronously);
        using (var c = Nova())
        {
            await Entrar(c, Identidade);
            using var a = new Arquivos(c);
            a.AoOferecer += _ => a.Baixar(); a.AoChegarNoWindows += (l, _) => chegou.TrySetResult(l); a.AoFalhar += m => chegou.TrySetException(new Exception(m));
            c.Iniciar();
            var l = await chegou.Task.WaitAsync(TimeSpan.FromSeconds(10));
            try { Assert.Equal(["1", "2", "3", "4"], l.Select(File.ReadAllText)); Assert.Equal(4, Directory.GetFiles(Path.GetDirectoryName(l[0])!).Length); }
            finally { Directory.Delete(Path.GetDirectoryName(l[0])!, true); }
        }
        await mac.WaitAsync(TimeSpan.FromSeconds(10));
    }

    /// Cancelar enquanto a pasta ainda e listada: um inicio depois do cancelamento deixaria uma copia aberta no Mac.
    [Fact]
    public async Task CancelarNuncaDeixaUmaCopiaAbertaNoMac()
    {
        var mac = Task.Run(async () =>
        {
            using var t = await porta.AcceptTcpClientAsync(); using var s = new SslStream(t.GetStream());
            await s.AuthenticateAsServerAsync(certificado);
            await Ler(s); await Mandar(s, Msg.Resposta, [1]);
            bool aberta = false; int sobraram = 0;
            while (true)
            {
                var (tipo, _) = await Ler(s);
                if (tipo == Msg.ArqInicio) aberta = true; else if (tipo == Msg.ArqCancelar) aberta = false;
                if (tipo == Msg.PedirChave && aberta) sobraram++; // marca o fim de cada tentativa
                if (tipo == Msg.Sair) return sobraram;
            }
        });
        Directory.CreateDirectory(pasta); for (int i = 0; i < 1500; i++) File.WriteAllText(Path.Combine(pasta, i + ".txt"), "x");
        var c = Nova(); await Entrar(c, Identidade); c.Iniciar();
        using (var a = new Arquivos(c))
            foreach (int espera in new[] { 0, 0, 5, 10, 20, 40, 80 })
            {
                a.Enviar([pasta]); await Task.Delay(espera); a.Cancelar();
                for (int i = 0; i < 200 && a.Enviando; i++) await Task.Delay(25);
                c.PedirChave();
            }
        c.Despedir(); c.Dispose();
        Assert.Equal(0, await mac.WaitAsync(TimeSpan.FromSeconds(20)));
    }

    /// Fechar a janela bem quando a reconexao completa. A janela nunca aparece; o caminho e o de verdade.
    [Fact]
    public async Task FecharDuranteAReconexaoAvisaOMac()
    {
        var mac = Task.Run(async () =>
        {
            using var t = await porta.AcceptTcpClientAsync(); using var s = new SslStream(t.GetStream());
            await s.AuthenticateAsServerAsync(certificado);
            await Ler(s); await Mandar(s, Msg.Resposta, [1]);
            try { while (true) if ((await Ler(s)).Tipo == Msg.Sair) return true; } catch (IOException) { return false; }
        });
        var pronta = new TaskCompletionSource<Conexao>(TaskCreationOptions.RunContinuationsAsynchronously);
        var janela = new TelaSessao(null, "teste", null, new Maquina { Som = false }, () => pronta.Task);
        typeof(TelaSessao).GetMethod("Caiu", System.Reflection.BindingFlags.Instance | System.Reflection.BindingFlags.NonPublic)!.Invoke(janela, ["queda", false]);
        var c = Nova(); await Entrar(c, Identidade);
        janela.Dispose();
        pronta.SetResult(c);
        Assert.True(await mac.WaitAsync(TimeSpan.FromSeconds(10)), "o Mac nao recebeu a despedida");
    }

    /// Fechar a janela no meio de uma copia: sem a despedida, o Mac acha que a rede caiu e fica um minuto aberto antes de bloquear.
    [Fact]
    public async Task FecharNoMeioDaCopiaAvisaOMac()
    {
        var comecou = new TaskCompletionSource(TaskCreationOptions.RunContinuationsAsynchronously);
        var mac = Task.Run(async () =>
        {
            using var t = await porta.AcceptTcpClientAsync(); t.ReceiveBufferSize = 64 * 1024; using var s = new SslStream(t.GetStream());
            await s.AuthenticateAsServerAsync(certificado);
            await Ler(s); await Mandar(s, Msg.Resposta, [1]);
            using var fim = new CancellationTokenSource(); using var vez = new SemaphoreSlim(1);
            async Task Responder(byte tipo, byte[] d) { await vez.WaitAsync(); try { await Mandar(s, tipo, d); } catch (Exception e) when (e is IOException or ObjectDisposedException) { } finally { vez.Release(); } }
            var imagem = Task.Run(async () => { while (!fim.IsCancellationRequested) { await Responder(Msg.Som, new byte[40_000]); await Task.Delay(2); } }); // a tela nao para de chegar
            try
            {
                for (int n = 0; ;)
                {
                    var (tipo, d) = await Ler(s);
                    if (tipo == Msg.Sair) return true;
                    if (tipo != Msg.ArqDados) continue;
                    await Task.Delay(30); // rede lenta: ha sempre arquivo a caminho
                    _ = Responder(Msg.ArqAckMac, d[..4]);
                    if (++n == 20) comecou.SetResult();
                }
            }
            catch (IOException) { return false; }
            finally { fim.Cancel(); await imagem; }
        });
        Directory.CreateDirectory(pasta); var arq = Path.Combine(pasta, "a.bin"); File.WriteAllBytes(arq, new byte[60_000_000]);
        var c = Nova(); await Entrar(c, Identidade);
        var caiu = false; c.AoCair += (_, _) => caiu = true;
        using var a = new Arquivos(c); c.Iniciar(); a.Enviar([arq]);
        await comecou.Task.WaitAsync(TimeSpan.FromSeconds(20));
        c.Despedir(); c.Dispose();
        Assert.True(await mac.WaitAsync(TimeSpan.FromSeconds(15)), "o Mac nao recebeu a despedida");
        Assert.False(caiu); // fechar de proposito nao e queda
    }
}
