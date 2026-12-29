namespace CommandRemoteDesktop;

/// A qualidade "Automática": recebe o atraso da rede uma vez por segundo e diz quantos Mbps pedir ao Mac.
/// Desce rapido quando a rede enche e sobe devagar, para a imagem nao ficar oscilando.
sealed class Rede
{
    public const int Inicial = 25;
    static readonly int[] Degraus = [2, 3, 6, 12, 25, 50, 80];
    const int Fila = 60;     // ms acima do normal desta rede: os dados estao fazendo fila
    /// Acima do inicial, so na rede de casa (em ms): fora dela, mais que isto enche a fila, e a imagem e o som engasgam.
    static int Perto(int mbps) => mbps switch { 80 => 3, 50 => 6, _ => int.MaxValue };
    const int Subir = 10, SubirNoMaximo = 120;

    readonly Queue<int> minuto = new(), ultimas = new();
    int degrau = Array.IndexOf(Degraus, Inicial), boas, espera = Subir, desdeSubida = 1000;

    public int Mbps => Degraus[degrau];

    /// De 0 (sem resposta) a 4 barrinhas.
    public int Sinal { get; private set; } = 4;

    /// `parado`: ha arquivo indo ou vindo, que enche a rede sozinho; ai o atraso nao diz nada sobre a imagem.
    /// Devolve true se o degrau mudou.
    public bool Medir(int ms, bool parado = false)
    {
        Por(minuto, ms, 60); Por(ultimas, ms, 5);
        Sinal = ms > 3000 ? 0 : ultimas.Average() switch { < 40 => 4, < 90 => 3, < 200 => 2, _ => 1 };
        if (desdeSubida < 1000 && ++desdeSubida == 60) espera = Subir; // a subida se sustentou
        if (parado) { ultimas.Clear(); boas = 0; return false; }

        int normal = minuto.Min(), cheias = ultimas.Count(a => a > normal + Fila);
        // Um engasgo isolado e comum no celular e nao conta; tres em cinco segundos, ou um muito longo, sim.
        if (cheias >= 3 || ms > 2500) return Descer();
        if (ultimas.Count == 5 && normal / 1.3 > Perto(Mbps)) return Descer(); // saiu de casa sem desconectar
        boas = cheias == 0 ? boas + 1 : 0;
        if (boas < espera || degrau == Degraus.Length - 1 || normal > Perto(Degraus[degrau + 1])) return false;
        degrau++; boas = 0; desdeSubida = 0;
        return true;
    }

    bool Descer()
    {
        // Subiu e logo encheu: esta rede nao aguenta mais que isso, entao demora mais para tentar de novo.
        if (desdeSubida < 20) espera = Math.Min(espera * 2, SubirNoMaximo);
        desdeSubida = 1000; boas = 0; ultimas.Clear();
        if (degrau == 0) return false;
        degrau--;
        return true;
    }

    static void Por(Queue<int> q, int v, int max) { q.Enqueue(v); if (q.Count > max) q.Dequeue(); }
}
