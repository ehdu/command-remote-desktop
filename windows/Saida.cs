namespace CommandRemoteDesktop;

/// O que espera para sair pela rede. Mouse, teclado e confirmacoes passam na frente dos arquivos; o resto sai na ordem em que entrou.
/// So arquivo e ultrapassado: um Ctrl+V que passasse na frente do texto copiado antes dele colaria a copia velha.
sealed class FilaDeSaida
{
    readonly LinkedList<(byte Tipo, byte[] Pacote)> itens = new();
    readonly object trava = new();
    bool fechada;

    static bool Arquivo(byte tipo) => tipo is Msg.ArqInicio or Msg.ArqDados or Msg.ArqFim;
    static bool ComPressa(byte tipo) => tipo is Msg.Mover or Msg.Botao or Msg.Roda or Msg.Tecla or Msg.Letra or Msg.Ping or Msg.Recebido or Msg.PedirChave or Msg.Qualidade or Msg.Pausar;

    public void Por(byte tipo, byte[] pacote)
    {
        lock (trava)
        {
            if (fechada) return;
            var antes = itens.Last;
            if (ComPressa(tipo)) while (antes != null && Arquivo(antes.Value.Tipo)) antes = antes.Previous;
            if (antes == null) itens.AddFirst((tipo, pacote)); else itens.AddAfter(antes, (tipo, pacote));
            Monitor.Pulse(trava);
        }
    }

    /// Espera ate haver o que mandar. null = fechou, e tudo o que faltava ja saiu.
    public byte[]? Tirar()
    {
        lock (trava)
        {
            while (itens.First == null) { if (fechada) return null; Monitor.Wait(trava); }
            var p = itens.First.Value.Pacote;
            itens.RemoveFirst();
            return p;
        }
    }

    /// `largarArquivos`: a sessao acabou de proposito; a despedida nao espera uma copia que ninguem vai usar.
    public void Fechar(bool largarArquivos = false)
    {
        lock (trava)
        {
            fechada = true;
            if (largarArquivos) for (var i = itens.First; i != null;) { var prox = i.Next; if (Arquivo(i.Value.Tipo)) itens.Remove(i); i = prox; }
            Monitor.PulseAll(trava);
        }
    }
}

/// Tamanho de cada pedaco de arquivo. Ha sempre ate `Janela` deles a caminho: numa rede lenta, pedacos grandes fariam fila na frente do mouse.
/// Cresce ate a rede comecar a fazer fila e encolhe quando a fila passa disso. De cada rodada vale a volta mais rapida: a oscilacao da rede atrasa umas, a fila atrasa todas.
/// E a mesma conta de mac/Saida.swift.
sealed class Pedacos
{
    public const int Janela = 8, Menor = 8 * 1024, Maior = 128 * 1024;
    const double Vazia = 12, Pouca = 30, Muita = 60; // ms acima do normal
    readonly Lock trava = new();
    readonly Queue<double> saidas = new();
    double normal = double.MaxValue, melhor = double.MaxValue;
    int voltas;
    public int Tamanho { get; private set; } = 16 * 1024;

    public void Saiu(double ms) { lock (trava) saidas.Enqueue(ms); }
    public void Chegou(double ms)
    {
        lock (trava)
        {
            if (!saidas.TryDequeue(out var saiu)) return;
            normal = Math.Min(normal, ms - saiu);
            melhor = Math.Min(melhor, ms - saiu);
            if (++voltas < Janela) return; // uma decisao por janela: antes disso, o que volta ainda e do tamanho anterior
            double fila = melhor - normal;
            melhor = double.MaxValue; voltas = 0;
            if (fila < Vazia) Tamanho = Math.Min(Maior, Tamanho * 3 / 2);
            else if (fila < Pouca) Tamanho = Math.Min(Maior, Tamanho * 11 / 10);
            else if (fila > Muita) Tamanho = Math.Max(Menor, Tamanho * 6 / 10);
        }
    }
}
