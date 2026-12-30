using System.Buffers.Binary;
using System.Collections.Concurrent;
using System.Net;
using System.Net.NetworkInformation;
using System.Net.Security;
using System.Net.Sockets;
using System.Security.Authentication;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;

namespace CommandRemoteDesktop;

/// Mensagens: [tipo: 1 byte][tamanho: 4 bytes, big-endian][conteudo]
static class Msg
{
    public const byte Entrar = 1, Mover = 2, Botao = 3, Roda = 4, Tecla = 5, Texto = 6, PedirChave = 7, Ping = 8, Recebido = 9;
    public const byte ArqInicio = 10, ArqDados = 11, ArqFim = 12, ArqAck = 13, ArqPedir = 14, ArqCancelar = 15, Qualidade = 16, Letra = 17, Sair = 18, Pausar = 19, CopiaEspera = 20;
    public const byte Resposta = 129, Tela = 130, Quadro = 131, TextoMac = 132, Pong = 133, Cursor = 134, Som = 135, Fundo = 146, ColarMenu = 147, Versao = 148;
    public const byte ArqOferta = 140, ArqDadosMac = 141, ArqFimMac = 142, ArqAckMac = 143, ArqPronto = 144, ArqErro = 145;
}

/// Numero da conversa entre os dois lados. Quem nao diz o seu e de antes de ele existir: vale 1.
/// Mensagem nova que o outro lado pode ignorar nao muda nada aqui; mudanca de formato aumenta `Atual`; `Minimo` so sobe quando a versao antiga nao da mais para atender.
static class Protocolo
{
    public const int Atual = 2, Minimo = 1;
    public static readonly string Versao = typeof(Protocolo).Assembly.GetName().Version?.ToString(3) ?? "";

    /// O que o Mac disse de si: {"protocolo":"2","versao":"0.1.0"}.
    public static (int Numero, string Versao) Ler(byte[] d)
    {
        try
        {
            var j = JsonSerializer.Deserialize<Dictionary<string, string>>(d);
            return (int.TryParse(j?.GetValueOrDefault("protocolo"), out var n) ? n : 1, j?.GetValueOrDefault("versao") ?? "");
        }
        catch (JsonException) { return (1, ""); }
    }
}

/// O Mac respondeu e nao aceitou: nao adianta tentar de novo.
sealed class Recusado(string motivo) : Exception(motivo);

/// Primeira vez neste endereco: falta a pessoa conferir o codigo. Nada foi enviado.
sealed class MacNovo(string identidade) : Exception { public string Identidade => identidade; }

sealed class Conexao : IDisposable
{
    public const int Porta = 25250;
    readonly TcpClient tcp = new() { NoDelay = true };
    readonly FilaDeSaida saida = new();
    /// So os testes mudam a porta.
    public int NaPorta { get; init; } = Porta;
    Stream rede = null!;
    int fechada;
    long ultimoSinal = Environment.TickCount64;
    /// Vem logo depois do login, antes da primeira tela. Um Mac antigo nao manda.
    public int ProtocoloDoMac { get; private set; } = 1;

    public event Action<int, int>? AoMudarTela;
    public event Action<byte[]>? AoReceberQuadro;
    public event Action<string>? AoReceberTexto;
    public event Action<byte[]>? AoReceberFundo;
    public event Action<byte[]>? AoReceberSom;
    public event Action? AoColarPeloMenu;
    public event Action<byte, byte[]>? AoReceberArquivo;
    public event Action<int, int, byte[]>? AoMudarCursor;
    /// Motivo, e se foi o Mac que encerrou de proposito.
    public event Action<string, bool>? AoCair;

    /// Conecta, confere se e o Mac certo e so entao faz login. Devolve um aviso do Mac, ou vazio. Lanca excecao com o motivo se for recusado.
    /// `identidade` = a impressao guardada deste Mac; vazia na primeira vez, e ai para antes da senha com MacNovo.
    public async Task<string> Entrar(string identidade, string endereco, string usuario, string senha, int maxMbps, bool som, string tela = "", bool bloquear = false, bool apagar = false, bool copiar = true, int tolerancia = 60)
    {
        using var limite = new CancellationTokenSource(TimeSpan.FromSeconds(12));
        IPAddress? ip = null; string veio = "";
        try
        {
            ip = IPAddress.TryParse(endereco, out var direto) ? direto
                : (await Dns.GetHostAddressesAsync(endereco, limite.Token)).OrderBy(a => a.AddressFamily == AddressFamily.InterNetwork ? 0 : 1).First();
            await tcp.ConnectAsync(ip, NaPorta, limite.Token);
            var tls = new SslStream(tcp.GetStream());
            rede = tls;
            // Nao ha autoridade que assine: vale a impressao que a pessoa conferiu, inteira, e mais nada.
            await tls.AuthenticateAsClientAsync(new SslClientAuthenticationOptions
            {
                TargetHost = "command-remote-desktop", EnabledSslProtocols = SslProtocols.Tls12 | SslProtocols.Tls13, AllowTlsResume = false, AllowRenegotiation = false,
                RemoteCertificateValidationCallback = (_, c, _, _) => { veio = c == null ? "" : Convert.ToHexString(SHA256.HashData(c.GetRawCertData())); return veio != "" && (identidade == "" || veio == identidade); },
            }, limite.Token);
            if (identidade == "") throw new MacNovo(veio);
            var login = JsonSerializer.SerializeToUtf8Bytes(new Dictionary<string, string> { ["usuario"] = usuario, ["senha"] = senha, ["maxMbps"] = (maxMbps > 0 ? maxMbps : Rede.Inicial).ToString(), ["som"] = som ? "1" : "0", ["tela"] = tela, ["idioma"] = Idioma.Atual, ["bloquear"] = bloquear ? "1" : "0", ["tolerancia"] = tolerancia.ToString(), ["apagar"] = apagar ? "1" : "0", ["copiar"] = copiar ? "1" : "0", ["protocolo"] = Protocolo.Atual.ToString(), ["versao"] = Protocolo.Versao });
            await rede.WriteAsync(Pacote(Msg.Entrar, login), limite.Token);
            var cab = new byte[5];
            await rede.ReadExactlyAsync(cab, limite.Token);
            int n = BinaryPrimitives.ReadInt32BigEndian(cab.AsSpan(1));
            if (cab[0] != Msg.Resposta || n < 1 || n > 4096) throw new Exception(T("Resposta inesperada do Mac."));
            var d = new byte[n];
            await rede.ReadExactlyAsync(d, limite.Token);
            var texto = Encoding.UTF8.GetString(d, 1, n - 1);
            if (d[0] != 1) throw new Recusado(texto);
            return texto;
        }
        catch (AuthenticationException) when (veio != "" && identidade != "" && veio != identidade)
        {
            Registro.Escrever("identidade diferente: senha nao enviada");
            throw new Recusado(T("Quem respondeu neste endereço não é o Mac que você conhece. A senha não foi enviada. Se você reinstalou o Mac, remova este computador em Avançado e conecte de novo."));
        }
        catch (AuthenticationException) { throw new Exception(T("Quem respondeu não tem conexão segura. A senha não foi enviada.")); }
        catch (Exception e) when (e is OperationCanceledException or SocketException && ip != null && DoTailscale(ip) && !TailscaleLigado()) { throw new Exception(T("O Tailscale está desligado neste computador. Ligue e tente de novo.")); }
        catch (OperationCanceledException) { throw new Exception(T("O Mac não respondeu. Veja se ele está ligado, na mesma rede ou no Tailscale, e com o Command Remote Desktop aberto.")); }
        catch (SocketException) { throw new Exception(T("Não foi possível conectar. Veja se o Mac está na mesma rede ou no Tailscale, e com o Command Remote Desktop aberto.")); }
        catch (IOException) { throw new Exception(T("O Mac encerrou a conexão.")); }
    }

    static bool DoTailscale(IPAddress ip)
    {
        var b = ip.GetAddressBytes();
        return b.Length == 4 && b[0] == 100 && (b[1] & 0xC0) == 64;
    }
    /// So para explicar melhor uma falha: quem protege a senha e a identidade do Mac.
    static bool TailscaleLigado()
    {
        try { return NetworkInterface.GetAllNetworkInterfaces().Any(i => i.OperationalStatus == OperationalStatus.Up && i.GetIPProperties().UnicastAddresses.Any(a => DoTailscale(a.Address))); }
        catch (NetworkInformationException) { return true; }
    }

    public void Iniciar()
    {
        Interlocked.Exchange(ref ultimoSinal, Environment.TickCount64);
        (leitor = new Thread(Ler) { IsBackground = true, Name = "rede-ler" }).Start();
        new Thread(Escrever) { IsBackground = true, Name = "rede-escrever" }.Start();
        new Thread(Pingar) { IsBackground = true, Name = "rede-ping" }.Start();
    }

    void Ler()
    {
        try
        {
            var cab = new byte[5];
            while (true)
            {
                rede.ReadExactly(cab);
                int n = BinaryPrimitives.ReadInt32BigEndian(cab.AsSpan(1));
                if (n < 0 || n > 64_000_000) throw new IOException("Mensagem invalida");
                var d = new byte[n];
                rede.ReadExactly(d);
                Interlocked.Exchange(ref ultimoSinal, Environment.TickCount64);
                if (despedindo) continue; // so falta o Mac fechar
                switch (cab[0])
                {
                    case Msg.Versao:
                        (ProtocoloDoMac, var versao) = Protocolo.Ler(d);
                        Registro.Escrever($"mac: versao {versao} protocolo {ProtocoloDoMac}");
                        break;
                    case Msg.Tela when ProtocoloDoMac < Protocolo.Minimo: Cair(T("O app do Mac é antigo demais para este computador. Atualize-o."), true); return;
                    case Msg.Tela when n == 8:
                        AoMudarTela?.Invoke(BinaryPrimitives.ReadInt32BigEndian(d), BinaryPrimitives.ReadInt32BigEndian(d.AsSpan(4)));
                        break;
                    case Msg.Quadro when n > 1: AoReceberQuadro?.Invoke(d); break;
                    case Msg.TextoMac: AoReceberTexto?.Invoke(Encoding.UTF8.GetString(d)); break;
                    case Msg.Pong when n == 8: MedirAtraso(BinaryPrimitives.ReadInt64BigEndian(d)); break;
                    case Msg.Fundo: AoReceberFundo?.Invoke(d); break;
                    case Msg.Som: AoReceberSom?.Invoke(d); break;
                    case Msg.ColarMenu: AoColarPeloMenu?.Invoke(); break;
                    case >= Msg.ArqOferta and <= Msg.ArqErro: AoReceberArquivo?.Invoke(cab[0], d); break;
                    case Msg.Cursor when n > 4: AoMudarCursor?.Invoke(BinaryPrimitives.ReadUInt16BigEndian(d), BinaryPrimitives.ReadUInt16BigEndian(d.AsSpan(2)), d[4..]); break;
                    case Msg.Resposta when n > 0 && d[0] == 0: Cair(Encoding.UTF8.GetString(d, 1, n - 1), true); return; // sem texto: o Mac esta reiniciando, fecha sem aviso
                }
            }
        }
        catch (Exception) { Cair(T("A conexão com o Mac caiu.")); }
    }

    int pings, somaAtraso, piorAtraso;
    int ultimoAtraso = -1;
    readonly ConcurrentQueue<long> semResposta = new();
    /// Uma vez por segundo: ida e volta ate o Mac em ms, ou ha quanto tempo se espera a resposta, se ela nao veio.
    public event Action<int>? AoMedir;
    static int Desde(long quando) => (int)System.Diagnostics.Stopwatch.GetElapsedTime(quando).TotalMilliseconds;
    void MedirAtraso(long enviado)
    {
        int ms = Desde(enviado);
        semResposta.TryDequeue(out _);
        Volatile.Write(ref ultimoAtraso, ms);
        somaAtraso += ms; piorAtraso = Math.Max(piorAtraso, ms);
        if (++pings < 10) return;
        Registro.Escrever($"rede: media={somaAtraso / pings}ms pior={piorAtraso}ms");
        pings = somaAtraso = piorAtraso = 0;
    }

    void Escrever()
    {
        try { while (saida.Tirar() is { } p) rede.Write(p); }
        catch (Exception) { Cair(T("A conexão com o Mac caiu.")); }
    }

    void Pingar()
    {
        while (fechada == 0)
        {
            int medida = semResposta.TryPeek(out var pendente) ? Desde(pendente) : Volatile.Read(ref ultimoAtraso);
            if (medida >= 0) AoMedir?.Invoke(medida);
            var d = new byte[8];
            var agora = System.Diagnostics.Stopwatch.GetTimestamp(); // o relogio comum anda de 16 em 16 ms
            BinaryPrimitives.WriteInt64BigEndian(d, agora);
            semResposta.Enqueue(agora);
            Enviar(Msg.Ping, d);
            // Trocou de Wi-Fi ou perdeu o sinal: o Windows levaria minutos para perceber sozinho.
            if (Environment.TickCount64 - Interlocked.Read(ref ultimoSinal) > 6000) { Cair(T("O Mac parou de responder.")); return; }
            Thread.Sleep(1000);
        }
    }

    void Cair(string motivo, bool definitivo = false)
    {
        if (Interlocked.Exchange(ref fechada, 1) != 0) return;
        tcp.Close();
        saida.Fechar();
        if (despedindo) return; // foi o Mac que fechou, porque pedimos
        Registro.Escrever("caiu: " + motivo);
        AoCair?.Invoke(motivo, definitivo);
    }

    static byte[] Pacote(byte tipo, ReadOnlySpan<byte> d)
    {
        var p = new byte[d.Length + 5];
        p[0] = tipo;
        BinaryPrimitives.WriteInt32BigEndian(p.AsSpan(1), d.Length);
        d.CopyTo(p.AsSpan(5));
        return p;
    }

    public void Enviar(byte tipo, ReadOnlySpan<byte> d)
    {
        if (fechada != 0) return;
        saida.Por(tipo, Pacote(tipo, d));
    }

    static void P(Span<byte> d, int i, ushort v) => BinaryPrimitives.WriteUInt16BigEndian(d[i..], v);

    public void Mover(ushort x, ushort y) { Span<byte> d = stackalloc byte[4]; P(d, 0, x); P(d, 2, y); Enviar(Msg.Mover, d); }
    public void Botao(byte b, bool apertou, ushort x, ushort y)
    {
        Span<byte> d = stackalloc byte[6];
        d[0] = b; d[1] = (byte)(apertou ? 1 : 0); P(d, 2, x); P(d, 4, y);
        Enviar(Msg.Botao, d);
    }
    public void Roda(short dx, short dy) { Span<byte> d = stackalloc byte[4]; P(d, 0, (ushort)dx); P(d, 2, (ushort)dy); Enviar(Msg.Roda, d); }
    /// A letra que o teclado do Windows produziu; o Mac descobre qual tecla dele escreve o mesmo.
    public void Letra(ushort codigo, string texto)
    {
        Span<byte> d = stackalloc byte[2 + texto.Length * 2];
        P(d, 0, codigo);
        for (int i = 0; i < texto.Length; i++) P(d, 2 + i * 2, texto[i]);
        Enviar(Msg.Letra, d);
    }
    public void Tecla(ushort codigo, bool apertou) { Span<byte> d = stackalloc byte[3]; P(d, 0, codigo); d[2] = (byte)(apertou ? 1 : 0); Enviar(Msg.Tecla, d); }
    public void Texto(string t) => Enviar(Msg.Texto, Encoding.UTF8.GetBytes(t));
    public void Qualidade(int mbps) { Span<byte> d = stackalloc byte[2]; P(d, 0, (ushort)mbps); Enviar(Msg.Qualidade, d); }
    /// Janela minimizada: o Mac para de mandar imagem. Um Mac com a versao antiga ignora.
    public void Pausar(bool sim) => Enviar(Msg.Pausar, [(byte)(sim ? 1 : 0)]);
    /// Ha uma copia grande aqui, que so vai quando colarem. Um Mac com a versao antiga ignora.
    public void AvisarCopia() => Enviar(Msg.CopiaEspera, default);
    /// A copia nao vai mais: o Mac solta o clique que segurou no "Colar" do menu.
    public void SoltarMenu() => Enviar(Msg.ArqCancelar, default);
    public void PedirChave() => Enviar(Msg.PedirChave, default);
    public void Recebido() => Enviar(Msg.Recebido, default);

    Thread? leitor;
    volatile bool despedindo;

    /// Fechou de proposito: avisa o Mac, que bloqueia na hora em vez de esperar uma reconexao.
    public void Despedir()
    {
        if (fechada != 0) return;
        despedindo = true;
        Enviar(Msg.Sair, default);
        saida.Fechar(largarArquivos: true);
        // Espera o Mac fechar, sem parar de ler: fechar aqui com imagem ainda chegando faz o Windows jogar fora o que nao saiu, e a despedida ia junto.
        if (leitor?.Join(5000) == false) Registro.Escrever("despedida sem resposta do Mac");
    }

    /// Entrou, mas a janela fechou nesse meio tempo. So fechar pareceria uma queda, e o Mac ficaria aberto esperando a pessoa voltar.
    public void Largar() { Iniciar(); Despedir(); Dispose(); }

    public void Dispose()
    {
        if (Interlocked.Exchange(ref fechada, 1) != 0) return;
        tcp.Close();
        saida.Fechar();
    }
}
