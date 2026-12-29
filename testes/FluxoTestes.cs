using System.Buffers.Binary;
using CommandRemoteDesktop;

/// Arquivos do Mac lidos por quem cola, sem o Mac: os pedacos entram a mao.
public class FluxoTestes
{
    readonly List<uint> pedidos = []; int confirmados, limpezas;
    FluxoMac Novo(params (string, long, bool)[] itens) => new(new ListaArq(7, [.. itens.Select(i => new ItemArq(i.Item1, i.Item2, i.Item3))]), pedidos.Add, _ => confirmados++, () => limpezas++);
    static byte[] Pedaco(params byte[] d) { var p = new byte[4 + d.Length]; BinaryPrimitives.WriteUInt32BigEndian(p, 7); d.CopyTo(p, 4); return p; }
    static byte[] Ler(FluxoMac f, int qual, long onde, int n) { var b = new byte[n]; int r = f.Ler(qual, onde, b, n); return b[..r]; }

    [Fact]
    public async Task LeEmOrdemPassandoPorPastas()
    {
        var f = Novo(("p", 0, true), ("p/a", 3, false), ("vazio", 0, false), ("b", 2, false));
        var a = Task.Run(() => Ler(f, 1, 0, 3));
        while (pedidos.Count == 0) await Task.Delay(5);
        Assert.True(f.Chegou(Pedaco(1, 2, 3))); Assert.True(f.Chegou(Pedaco(4, 5)));
        Assert.Equal([1, 2, 3], await a);
        Assert.Empty(Ler(f, 2, 0, 10));
        Assert.Equal([4, 5], Ler(f, 3, 0, 10));
        Assert.Equal([7u], pedidos); Assert.Equal(2, confirmados); Assert.False(f.Andando);
    }

    [Fact]
    public async Task QuebrarSoltaQuemEspera()
    {
        var f = Novo(("a", 3, false));
        var a = Task.Run(() => Ler(f, 0, 0, 3));
        while (pedidos.Count == 0) await Task.Delay(5);
        f.Quebrar();
        await Assert.ThrowsAsync<IOException>(() => a.WaitAsync(TimeSpan.FromSeconds(5)));
    }

    [Fact]
    public async Task ColarDeNovoEsperaOQueAindaVinha()
    {
        var f = Novo(("a", 2, false));
        var a = Task.Run(() => Ler(f, 0, 0, 1));
        while (pedidos.Count == 0) await Task.Delay(5);
        f.Chegou(Pedaco(1, 2)); await a;
        f.Largar(); Assert.Equal(1, limpezas);
        var b = Task.Run(() => Ler(f, 0, 0, 2));
        while (pedidos.Count < 2) await Task.Delay(5);
        Assert.Equal(0u, pedidos[1]);
        f.Chegou(Pedaco(9, 9));       // sobra do pedido anterior: ignorada
        Assert.True(f.Limpou()); Assert.Equal(7u, pedidos[2]);
        f.Chegou(Pedaco(1, 2));
        Assert.Equal([1, 2], await b.WaitAsync(TimeSpan.FromSeconds(5)));
    }
}
