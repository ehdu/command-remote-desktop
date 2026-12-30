using System.Text.Json;
using CommandRemoteDesktop;

/// Os Macs guardados nao podem sumir por causa de um arquivo estragado ou ocupado.
[Collection("pasta")]
public sealed class ConfigTestes : IDisposable
{
    readonly string antes = Registro.Pasta, raiz = Path.Combine(Path.GetTempPath(), "crd-teste-" + Guid.NewGuid().ToString("N"));
    string Arquivo => Path.Combine(Registro.Pasta, "config.json");
    string Reserva => Arquivo + ".reserva";
    string Danificado => Arquivo + ".danificado";

    public ConfigTestes() { Registro.Pasta = Path.Combine(raiz, "app"); }
    public void Dispose() { Registro.Pasta = antes; if (Directory.Exists(raiz)) Directory.Delete(raiz, true); }

    static void Guardar(params string[] enderecos)
    {
        var c = new Config();
        foreach (var e in enderecos) c.Maquinas.Add(new Maquina { Endereco = e, Identidade = "AA" + e });
        c.Gravar();
    }
    static string[] Lidos() => [.. Config.Ler().Maquinas.Select(m => m.Endereco)];

    [Fact]
    public void QuemJaUsavaContinuaComUmMinuto()
    {
        Directory.CreateDirectory(Registro.Pasta);
        File.WriteAllText(Arquivo, """{"Maquinas": [{"Endereco": "mac1", "Bloquear": true}]}""");
        Assert.Equal(60, Config.Ler().Maquinas[0].Tolerancia);
    }

    [Fact]
    public void RegistroSemPermissaoNaoDerrubaOApp()
    {
        Registro.Escrever("um"); var arq = Path.Combine(Registro.Pasta, "registro.txt");
        File.SetAttributes(arq, FileAttributes.ReadOnly);
        try { Registro.Escrever("dois"); } finally { File.SetAttributes(arq, FileAttributes.Normal); }
        Assert.Single(File.ReadAllLines(arq));
    }

    [Fact] public void PrimeiraVezComecaVazia() => Assert.Empty(Lidos());

    [Fact]
    public void GravaELe()
    {
        Guardar("mac1", "mac2");
        Assert.Equal(["mac1", "mac2"], Lidos());
        Assert.Equal("AAmac1", Config.Ler().Maquinas[0].Identidade);
        Assert.Equal(["config.json", "config.json.reserva"], Directory.GetFiles(Registro.Pasta).Select(Path.GetFileName).Where(n => n != "registro.txt").Order());
    }

    [Theory]
    [InlineData("")]
    [InlineData("null")]
    [InlineData("{\"Maquinas\": [{\"Ender")]
    [InlineData("{\"Maquinas\": null}")]
    public void EstragadoVoltaDaReserva(string conteudo)
    {
        Guardar("mac1");
        File.WriteAllText(Arquivo, conteudo);
        Assert.Equal(["mac1"], Lidos());
        Assert.Equal(conteudo, File.ReadAllText(Danificado));
    }

    [Fact]
    public void SumiuVoltaDaReserva()
    {
        Guardar("mac1");
        File.Delete(Arquivo);
        Assert.Equal(["mac1"], Lidos());
    }

    [Fact]
    public void OcupadoNaoEApagadoPelaProximaGravacao()
    {
        Guardar("mac1");
        Config lida;
        using (File.Open(Arquivo, FileMode.Open, FileAccess.Read, FileShare.None)) lida = Config.Ler();
        Assert.Empty(lida.Maquinas);
        lida.Maquinas.Add(new Maquina { Endereco = "outro" });
        lida.Gravar();
        Assert.Equal(["mac1"], Lidos());
    }

    [Fact]
    public void OcupadoPorUmInstanteELido()
    {
        Guardar("mac1");
        var f = File.Open(Arquivo, FileMode.Open, FileAccess.Read, FileShare.None);
        var solta = new Thread(() => { Thread.Sleep(60); f.Dispose(); }); // linha propria: a fila de tarefas demora numa maquina ocupada
        solta.Start();
        Assert.Equal(["mac1"], Lidos());
        solta.Join();
    }

    [Fact]
    public void RemovidoNaoFicaEmNenhumArquivo()
    {
        Guardar("mac1", "segredo");
        File.WriteAllText(Danificado, "segredo");
        var c = Config.Ler();
        c.Maquinas.RemoveAll(m => m.Endereco == "segredo");
        c.Gravar(); Config.EsquecerDanificado();
        Assert.All(Directory.GetFiles(Registro.Pasta, "config*"), a => Assert.DoesNotContain("segredo", File.ReadAllText(a)));
    }

    [Fact]
    public void LeOFormatoComUmaMaquinaSo()
    {
        Directory.CreateDirectory(Registro.Pasta);
        File.WriteAllText(Arquivo, "{\"Endereco\":\"velho\",\"Usuario\":\"eu\"}");
        Assert.Equal(["velho"], Lidos());
    }

    [Fact]
    public void TrazDoNomeAntigoDoApp()
    {
        var p = Path.Combine(raiz, "MacRemoto"); Directory.CreateDirectory(p);
        File.WriteAllText(Path.Combine(p, "config.json"), "{\"Maquinas\":[{\"Endereco\":\"antigo\"}]}");
        Assert.Equal(["antigo"], Lidos());
    }
}
