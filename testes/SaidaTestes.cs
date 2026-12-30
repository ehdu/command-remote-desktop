using CommandRemoteDesktop;

public class SaidaTestes
{
    static string Sai(FilaDeSaida f) { f.Fechar(); var s = ""; while (f.Tirar() is { } p) s += (char)p[0]; return s; }
    static FilaDeSaida Com(params (byte, char)[] itens) { var f = new FilaDeSaida(); foreach (var (t, c) in itens) f.Por(t, [(byte)c]); return f; }

    [Fact] public void MouseETecladoPassamNaFrenteDosArquivos() =>
        Assert.Equal("12abc", Sai(Com((Msg.ArqInicio, 'a'), (Msg.ArqDados, 'b'), (Msg.Mover, '1'), (Msg.ArqFim, 'c'), (Msg.Tecla, '2'))));
    [Fact] public void ColarNaoPassaNaFrenteDoTextoCopiado() =>
        Assert.Equal("at1b", Sai(Com((Msg.ArqDados, 'a'), (Msg.Texto, 't'), (Msg.ArqDados, 'b'), (Msg.Tecla, '1'))));
    [Fact] public void CancelarNaoPassaNaFrenteDaCopia() =>
        Assert.Equal("abx", Sai(Com((Msg.ArqInicio, 'a'), (Msg.ArqDados, 'b'), (Msg.ArqCancelar, 'x'))));

    [Fact]
    public void DespedidaNaoEsperaArquivos()
    {
        var f = Com((Msg.ArqDados, 'a'), (Msg.Texto, 't'), (Msg.ArqDados, 'b'), (Msg.Sair, 's'));
        f.Fechar(largarArquivos: true);
        Assert.Equal("ts", Sai(f));
    }

    [Fact]
    public async Task FecharSoltaQuemEspera()
    {
        var f = new FilaDeSaida(); var t = Task.Run(f.Tirar);
        await Task.Delay(50); f.Fechar();
        Assert.Null(await t.WaitAsync(TimeSpan.FromSeconds(5)));
        f.Por(Msg.Tecla, [1]); Assert.Null(f.Tirar());
    }

    /// Manda sem parar por uma rede de mentira. Devolve a fila no fim, em ms, e quanto da rede foi usado.
    static (double Fila, double Uso, int Tamanho) Copiar(double mbps, double ida)
    {
        var p = new Pedacos(); var voo = new Queue<double>(); double agora = 0, livre = 0, bits = 0, fila = 0;
        while (agora < 20_000)
        {
            while (voo.Count < Pedacos.Janela)
            {
                double b = p.Tamanho * 8; p.Saiu(agora);
                livre = Math.Max(livre, agora) + b / (mbps * 1000); voo.Enqueue(livre + ida);
                if (agora > 10_000) { bits += b; fila = Math.Max(fila, livre - agora); }
            }
            agora = voo.Dequeue(); p.Chegou(agora);
        }
        return (fila, bits / 10_000 / (mbps * 1000), p.Tamanho);
    }
    [Fact] public void RedeLentaUsaPedacosPequenos() { var (fila, uso, _) = Copiar(10, 40); Assert.True(fila < 100 && uso > 0.9, $"{fila} {uso}"); }
    [Fact] public void CopiaDeForaNaoAtrasaOMouse() { var (fila, uso, _) = Copiar(50, 13); Assert.True(fila < 60 && uso > 0.9, $"{fila} {uso}"); }
    [Fact] public void RedeDeCasaUsaOMaior() { var (_, uso, t) = Copiar(900, 2); Assert.Equal(Pedacos.Maior, t); Assert.True(uso > 0.9, $"{uso}"); }
    [Fact] public void RedeLongeNaoFicaPresaNosPequenos() => Assert.Equal(Pedacos.Maior, Copiar(500, 250).Tamanho);
}
